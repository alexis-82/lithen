#!/usr/bin/env bash
# Pubblica una release sul sito: repository apt, dnf e pacman generati e firmati in
# locale (la chiave privata non va mai sul server), poi caricati con rsync.
#   scripts/publish-release.sh            versione di config/version.env
# Prima: scripts/package.sh e scripts/sign-release.sh (SHA256SUMS.asc, .sig Arch).
# Variabili: REMOTO (predefinito lithen:/srv/lithen, host di ~/.ssh/config),
# TIENI (versioni tenute nei repository, predefinito 3).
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
FIRMA="$ROOT/scripts/sign-release.sh"
NOME=lithen-browser
SITO="$(sed -n 's/^SITO=//p' "$ROOT/branding/branding.env")"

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
mkdir -p "$REPO"/{apt/pool/main/l/$NOME,rpm,arch,scarica}
rsync -a --delete "$REMOTO/apt/" "$REPO/apt/"
rsync -a --delete "$REMOTO/rpm/" "$REPO/rpm/"
rsync -a --delete "$REMOTO/arch/" "$REPO/arch/"
rsync -a --delete "$REMOTO/scarica/" "$REPO/scarica/"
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
for d in apt rpm arch scarica; do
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
