#!/usr/bin/env bash
# Pubblica una release sul sito: repository apt, dnf e pacman generati e firmati in
# locale (la chiave privata non va mai sul server), poi caricati con rsync.
#   scripts/publish-release.sh            versione di config/version.env
# Prima: scripts/package.sh e scripts/sign-release.sh (SHA256SUMS.asc, .sig Arch).
# In Git Bash su Windows pubblica invece l'installer di Windows (pubblica_windows),
# con ssh e scp al posto di rsync: servono ssh verso REMOTO e la sottochiave GPG.
# Variabili: REMOTO (predefinito lithen:/srv/lithen, host di ~/.ssh/config),
# TIENI (versioni tenute nei repository, predefinito 3), SCADENZA_GIORNI (validità del
# manifesto update.json, predefinito 60).
# Idempotente: riparte dallo stato del server, aggiunge la versione, tiene le ultime
# TIENI, rigenera e rifirma gli indici. Indici e metadati: apt-ftparchive e
# createrepo_c in un container Debian, repo-add sul sistema (serve Arch o derivata).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/version.env"
# shellcheck source=/dev/null
source "$ROOT/config/firma.env"
VERSIONE="${BRAVE_CORE_TAG#v}-$LITHEN_REVISION"
DIST="$ROOT/work/dist/$VERSIONE"
REPO="$ROOT/work/repo"
REMOTO="${REMOTO:-lithen:/srv/lithen}"
TIENI="${TIENI:-3}"
SCADENZA_GIORNI="${SCADENZA_GIORNI:-60}"
FIRMA="$ROOT/scripts/sign-release.sh"
NOME=lithen-browser
SITO="$(sed -n 's/^SITO=//p' "$ROOT/branding/branding.env")"

# shellcheck source=scripts/host.sh
source "$ROOT/scripts/host.sh"

# Su Windows (Git Bash, senza rsync né jq) si pubblica solo l'installer di Windows:
# cartella windows/ del server e voce "windows" del manifesto. La parte Linux la
# pubblica lo stesso script dal PC Linux; ciascuna lascia intatta quella dell'altra.
#   windows/<versione>/lithen-<versione>-setup.exe, SHA256SUMS, SHA256SUMS.asc
#   windows/lithen-setup.exe, windows/SHA256SUMS(.asc)   collegamenti all'ultima
pubblica_windows() {
  local exe="lithen-$VERSIONE-setup.exe" host="${REMOTO%%:*}" base="${REMOTO#*:}"
  local w ora dimensione impronta url tmp
  for f in "$DIST/$exe" "$DIST/SHA256SUMS" "$DIST/SHA256SUMS.asc"; do
    [[ -f "$f" ]] || {
      echo "manca $f: scripts/package.sh, poi scripts/sign-release.sh (serve la sottochiave GPG di firma anche su questo PC)" >&2
      exit 1
    }
  done
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'" EXIT
  gpg --dearmor < "$ROOT/packaging/chiave-pubblica.asc" > "$tmp/k.gpg"
  gpgv --quiet --keyring "$tmp/k.gpg" "$DIST/SHA256SUMS.asc" "$DIST/SHA256SUMS"
  (cd "$DIST" && sha256sum --quiet -c SHA256SUMS)
  impronta="$(sha256sum "$DIST/$exe" | cut -d' ' -f1)"
  dimensione="$(stat -c %s "$DIST/$exe")"
  # Il browser accetta l'installer solo da https://www.lithen.it o lithen.it.
  url="https://www.${SITO#https://}"
  url="${url/www.www./www.}/windows/$VERSIONE/$exe"

  echo "== 1/4 manifesto attuale del server"
  ssh "$host" "cat '$base/update/update.json' 2>/dev/null || echo '{}'" > "$tmp/update.json"

  echo "== 2/4 voce windows del manifesto ($VERSIONE, scade tra $SCADENZA_GIORNI giorni)"
  ora="$(date -u +%s)"
  "$PYTHON" -I - "$tmp/update.json" "$ora" "$((ora + SCADENZA_GIORNI * 86400))" \
    "${BRAVE_CORE_TAG#v}" "$LITHEN_REVISION" "$CHROMIUM_VERSION" \
    "$url" "$impronta" "$dimensione" <<'EOF'
import json, sys
f, ora, scade, brave, rev, chromium, url, sha256, size = sys.argv[1:]
with open(f, encoding="utf-8") as h:
    m = json.load(h)
m.update(format=1, issued=int(ora), expires=int(scade))
m["windows"] = {"brave": brave, "revision": int(rev), "chromium": chromium,
                "url": url, "sha256": sha256, "size": int(size)}
# Stessa forma di jq (indentazione di 2 spazi, a capo finale): si firmano questi byte.
with open(f, "w", encoding="utf-8", newline="\n") as h:
    h.write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF
  "$FIRMA" --update "$tmp/update.json" > /dev/null

  echo "== 3/4 caricamento su $REMOTO"
  # Installer in una cartella provvisoria, rinominata a caricamento finito; poi
  # manifesto e firma spostati insieme, così non restano mai una nuova e una vecchia.
  w="$base/windows"
  ssh "$host" "mkdir -p '$w' '$base/update' && rm -rf '$w/.$VERSIONE' && mkdir '$w/.$VERSIONE'"
  scp -q "$DIST/$exe" "$DIST/SHA256SUMS" "$DIST/SHA256SUMS.asc" "$host:$w/.$VERSIONE/"
  scp -q "$tmp/update.json" "$host:$base/update/update.json.nuovo"
  scp -q "$tmp/update.json.sig" "$host:$base/update/update.json.sig.nuovo"
  ssh "$host" "set -e
    rm -rf '$w/$VERSIONE' && mv '$w/.$VERSIONE' '$w/$VERSIONE'
    ln -sfn '$VERSIONE/$exe' '$w/lithen-setup.exe'
    ln -sfn '$VERSIONE/SHA256SUMS' '$w/SHA256SUMS'
    ln -sfn '$VERSIONE/SHA256SUMS.asc' '$w/SHA256SUMS.asc'
    mv '$base/update/update.json.nuovo' '$base/update/update.json'
    mv '$base/update/update.json.sig.nuovo' '$base/update/update.json.sig'
    cd '$w' && ls -1d [0-9]*/ | tr -d / | sort -rV | tail -n +$((TIENI + 1)) | while read -r v; do
      echo \"  tolto \$v\"; rm -rf \"\$v\"
    done"

  echo "== 4/4 verifica dal sito"
  curl -fsSL "$SITO/update/update.json" -o "$tmp/sito.json"
  curl -fsSL "$SITO/update/update.json.sig" -o "$tmp/sito.json.sig"
  openssl pkeyutl -verify -rawin -pubin -inkey "$ROOT/packaging/chiave-update-ed25519.pub" \
    -in "$tmp/sito.json" -sigfile "$tmp/sito.json.sig" 2>&1 | sed 's/^/  update: /' | tail -1
  cmp -s "$tmp/sito.json" "$tmp/update.json" || { echo "  update: il sito serve un manifesto diverso" >&2; exit 1; }
  # L'installer come lo scaricano il browser (url del manifesto) e il pulsante del sito.
  for u in "$url" "$SITO/windows/lithen-setup.exe"; do
    [[ "$(curl -fsSL "$u" | sha256sum | cut -d' ' -f1)" == "$impronta" ]] \
      || { echo "  installer: $u non corrisponde" >&2; exit 1; }
  done
  echo "  installer: SHA256 e dimensione ($dimensione byte) corrispondono"
  echo "Pubblicata $VERSIONE per Windows."
}

if ((HOST_WINDOWS)); then
  pubblica_windows
  exit 0
fi

DEB="$DIST/${NOME}_${VERSIONE}_amd64.deb"
RPM="$DIST/$NOME-$VERSIONE.x86_64.rpm"
PKG="$DIST/$NOME-$VERSIONE-x86_64.pkg.tar.zst"
for f in "$DEB" "$RPM" "$PKG" "$PKG.sig" "$DIST/SHA256SUMS.asc"; do
  [[ -f "$f" ]] || { echo "manca $f: scripts/package.sh e scripts/sign-release.sh" >&2; exit 1; }
done
# gpgv vuole un portachiavi binario in un file vero (non una pipe).
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
gpg --dearmor < "$ROOT/packaging/chiave-pubblica.asc" > "$TMP/k.gpg"
gpgv --quiet --keyring "$TMP/k.gpg" "$DIST/SHA256SUMS.asc" "$DIST/SHA256SUMS"
(cd "$DIST" && sha256sum --quiet -c SHA256SUMS)

echo "== 1/6 stato attuale del server"
mkdir -p "$REPO"/{apt/pool/main/l/$NOME,rpm,arch,scarica,update}
rsync -a --delete "$REMOTO/apt/" "$REPO/apt/"
rsync -a --delete "$REMOTO/rpm/" "$REPO/rpm/"
rsync -a --delete "$REMOTO/arch/" "$REPO/arch/"
rsync -a --delete "$REMOTO/scarica/" "$REPO/scarica/"
# Al primo giro la cartella sul server non c'è ancora.
rsync -a --delete "$REMOTO/update/" "$REPO/update/" 2>/dev/null || true
mkdir -p "$REPO/apt/pool/main/l/$NOME"

echo "== 2/6 pacchetti $VERSIONE (tenute le ultime $TIENI versioni)"
cp -u "$DEB" "$REPO/apt/pool/main/l/$NOME/"
cp -u "$RPM" "$REPO/rpm/"
cp -u "$PKG" "$PKG.sig" "$REPO/arch/"
# Elenco dei file per versione, dalla più nuova; si cancellano quelli oltre TIENI.
pota() { # cartella glob
  local d="$1" g="$2"
  # shellcheck disable=SC2012
  ls -1 "$d"/$g 2>/dev/null | sort -rV | tail -n +$((TIENI + 1)) | while read -r f; do
    echo "  tolto ${f##*/}"; rm -f "$f" "$f.sig"
  done
}
pota "$REPO/apt/pool/main/l/$NOME" "${NOME}_*_amd64.deb"
pota "$REPO/rpm" "$NOME-*.x86_64.rpm"
pota "$REPO/arch" "$NOME-*-x86_64.pkg.tar.zst"

echo "== 3/6 indici apt e dnf (container Debian)"
rm -rf "$REPO/apt/dists"
podman run --rm -v "$REPO:/repo:Z" docker.io/library/debian:12-slim bash -c '
set -euo pipefail
apt-get update -qq && apt-get install -y -qq --no-install-recommends apt-utils createrepo-c rpm > /dev/null 2>&1
cd /repo/apt
B=dists/stable/main/binary-amd64
mkdir -p "$B"
apt-ftparchive packages pool > "$B/Packages"
gzip -9nk "$B/Packages"
apt-ftparchive \
  -o APT::FTPArchive::Release::Origin=Lithen \
  -o APT::FTPArchive::Release::Label=Lithen \
  -o APT::FTPArchive::Release::Suite=stable \
  -o APT::FTPArchive::Release::Codename=stable \
  -o APT::FTPArchive::Release::Architectures=amd64 \
  -o APT::FTPArchive::Release::Components=main \
  release dists/stable > /tmp/Release
mv /tmp/Release dists/stable/Release
cd /repo/rpm
rm -rf repodata
createrepo_c --quiet --general-compress-type=gz .'
# Con podman senza root, root nel container è l'utente stesso: i file restano suoi.

echo "== 4/6 database pacman"
rm -f "$REPO/arch"/lithen.{db,files}*
(cd "$REPO/arch" && repo-add -q lithen.db.tar.gz "$NOME"-*-x86_64.pkg.tar.zst)

echo "== 5/6 firme"
"$FIRMA" --inrelease "$REPO/apt/dists/stable/Release" > /dev/null
"$FIRMA" --asc "$REPO/rpm/repodata/repomd.xml" > /dev/null
"$FIRMA" --sig "$REPO/arch/lithen.db.tar.gz" > /dev/null
"$FIRMA" --sig "$REPO/arch/lithen.files.tar.gz" > /dev/null
# pacman scarica lithen.db e lithen.db.sig: lithen.db è un collegamento al .tar.gz.
ln -sf lithen.db.tar.gz.sig "$REPO/arch/lithen.db.sig"
ln -sf lithen.files.tar.gz.sig "$REPO/arch/lithen.files.sig"
for p in "$REPO/arch/$NOME"-*-x86_64.pkg.tar.zst; do
  [[ -f "$p.sig" ]] || "$FIRMA" --sig "$p" > /dev/null
done
echo "  InRelease, repomd.xml.asc, lithen.db.sig, lithen.files.sig"

# Manifesto dell'avviso di nuova release, letto dal browser (Task 34b). Una voce per
# piattaforma: qui si aggiorna solo "linux", le altre restano come sul server.
# "expires" in secondi Unix: il browser scarta un manifesto scaduto, così chi controlla
# il server non può tenere in vita a lungo un manifesto vecchio. Si firmano i byte
# esatti del file, che il browser verifica prima di leggerlo.
MANIFESTO="$REPO/update/update.json"
ORA="$(date -u +%s)"
[[ -f "$MANIFESTO" ]] || echo '{}' > "$MANIFESTO"
jq --argjson ora "$ORA" --argjson scade "$((ORA + SCADENZA_GIORNI * 86400))" \
  --arg brave "${BRAVE_CORE_TAG#v}" --argjson rev "$LITHEN_REVISION" \
  --arg chromium "$CHROMIUM_VERSION" \
  '.format = 1 | .issued = $ora | .expires = $scade
   | .linux = {brave: $brave, revision: $rev, chromium: $chromium}' \
  "$MANIFESTO" > "$TMP/update.json"
mv "$TMP/update.json" "$MANIFESTO"
"$FIRMA" --update "$MANIFESTO" > /dev/null
echo "  update.json.sig (scade tra $SCADENZA_GIORNI giorni)"

# Chiavi e configurazione dei repository per i comandi del sito: gli stessi file
# che i pacchetti installano (scripts/repo-config.sh), con gli stessi nomi.
CONF="$REPO/.conf"
"$ROOT/scripts/repo-config.sh" "$CONF"
cp "$CONF/chiave.gpg" "$REPO/$NOME.gpg"
cp "$CONF/chiave.asc" "$REPO/$NOME.asc"
cp "$CONF/apt.sources" "$REPO/apt/$NOME.sources"
rm -f "$REPO/rpm/lithen.repo"   # nome usato fino al 2026-11-28
cp "$CONF/yum.repo" "$REPO/rpm/$NOME.repo"
# Archivio dei sorgenti della versione (patch, script, marchio: gli stessi file del
# repository pubblico, config/pubblici.txt), dall'ultimo commit. Con modifiche non
# committate in quei file l'archivio non corrisponderebbe alla release: ci si ferma.
mapfile -t PUBBLICI < <(grep -v -e '^#' -e '^$' "$ROOT/config/pubblici.txt")
if ! git -C "$ROOT" diff --quiet HEAD -- "${PUBBLICI[@]}"; then
  echo "modifiche non committate nei file pubblici: committa prima di pubblicare" >&2
  exit 1
fi
SORGENTI="lithen-$VERSIONE-sorgenti.tar.gz"
mkdir -p "$REPO/scarica/sorgenti"
git -C "$ROOT" archive --format=tar.gz --prefix="lithen-$VERSIONE/" \
  -o "$REPO/scarica/sorgenti/$SORGENTI" HEAD -- "${PUBBLICI[@]}"
ln -sfn "sorgenti/$SORGENTI" "$REPO/scarica/lithen-sorgenti.tar.gz"

# Pulsanti di download del sito: collegamenti all'ultima versione.
ln -sfn "../apt/pool/main/l/$NOME/${DEB##*/}" "$REPO/scarica/$NOME.deb"
ln -sfn "../rpm/${RPM##*/}" "$REPO/scarica/$NOME.rpm"
ln -sfn "../arch/${PKG##*/}" "$REPO/scarica/$NOME.pkg.tar.zst"
ln -sfn "../arch/${PKG##*/}.sig" "$REPO/scarica/$NOME.pkg.tar.zst.sig"

echo "== 6/6 caricamento su $REMOTO"
# --delay-updates: i file nuovi compaiono tutti insieme alla fine di ogni cartella,
# così gli indici non puntano a pacchetti ancora in viaggio.
for d in apt rpm arch scarica update; do
  rsync -az --delete --delay-updates "$REPO/$d/" "$REMOTO/$d/"
done
rsync -az "$REPO/$NOME.gpg" "$REPO/$NOME.asc" "$REMOTO/"

echo "Pubblicata $VERSIONE. Verifica:"
curl -fsSL "$SITO/apt/dists/stable/InRelease" -o "$TMP/InRelease"
gpgv --quiet --keyring "$TMP/k.gpg" "$TMP/InRelease" 2>&1 | sed 's/^/  apt: /' | tail -1
curl -fsSL "$SITO/rpm/repodata/repomd.xml" -o "$TMP/repomd.xml"
curl -fsSL "$SITO/rpm/repodata/repomd.xml.asc" -o "$TMP/repomd.xml.asc"
gpgv --quiet --keyring "$TMP/k.gpg" "$TMP/repomd.xml.asc" "$TMP/repomd.xml" 2>&1 | sed 's/^/  dnf: /' | tail -1
curl -fsSL "$SITO/arch/lithen.db" -o "$TMP/lithen.db"
curl -fsSL "$SITO/arch/lithen.db.sig" -o "$TMP/lithen.db.sig"
gpgv --quiet --keyring "$TMP/k.gpg" "$TMP/lithen.db.sig" "$TMP/lithen.db" 2>&1 | sed 's/^/  pacman: /' | tail -1
curl -fsSL "$SITO/update/update.json" -o "$TMP/update.json"
curl -fsSL "$SITO/update/update.json.sig" -o "$TMP/update.json.sig"
openssl pkeyutl -verify -rawin -pubin -inkey "$ROOT/packaging/chiave-update-ed25519.pub" \
  -in "$TMP/update.json" -sigfile "$TMP/update.json.sig" 2>&1 | sed 's/^/  update: /' | tail -1
