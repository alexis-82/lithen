#!/usr/bin/env bash
# Pacchetti .deb, .rpm e Arch (Linux) o installer .exe (Windows, Git Bash) dalla
# build Release, con i dati del fork accanto al binario.
#   scripts/package.sh
# Prima: scripts/build.sh Release e gli script dei dati (fetch-components.py,
# fetch-brave-data.sh, fetch-adblock-resources.sh, install-dictionaries.sh) su Release.
# Usa il target dell'installer di Chromium con gli argomenti della build già fatta,
# quindi non ricompila: crea solo i pacchetti (circa 10 minuti, compressione xz).
# Uscita: work/dist/<versione>-<revisione>/ con i pacchetti, il PKGBUILD in arch/ e SHA256SUMS.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/work/src/out/Release"
# shellcheck source=host.sh
source "$ROOT/scripts/host.sh"
# shellcheck source=/dev/null
source "$ROOT/config/version.env"
VERSION="${BRAVE_CORE_TAG#v}"
# Come in build.sh, che package.sh lancia con lo stesso ambiente.
REVISION="${BRAVE_FORK_REVISION:-$LITHEN_REVISION}"
DEST="$ROOT/work/dist/$VERSION-$REVISION"

# Windows (Git Bash): mini_installer di Chromium, installazione per utente in
# %LOCALAPPDATA%, dentro le pagine classiche di Inno Setup. Stessi argomenti di
# GN della build Release (build.sh), quindi ninja crea solo l'archivio e il
# mini_installer. I dati del fork vanno nell'archivio (patch chromium/0038):
# se mancano la creazione si ferma.
# Uscita: work/dist/<versione>-<revisione>/lithen-<versione>-<revisione>-setup.exe
# e SHA256SUMS. Nessuna firma Authenticode.
if ((HOST_WINDOWS)); then
  if [[ ! -f "$OUT/lithen.exe" ]]; then
    echo "Manca la build Release: scripts/build.sh Release" >&2
    exit 1
  fi
  # Inno Setup 6 (winget install JRSoftware.InnoSetup), oppure ISCC=percorso.
  if [[ -z "${ISCC:-}" ]]; then
    for c in "$LOCALAPPDATA/Programs/Inno Setup 6/ISCC.exe" \
             "${PROGRAMFILES:-C:/Program Files} (x86)/Inno Setup 6/ISCC.exe" \
             "C:/Program Files (x86)/Inno Setup 6/ISCC.exe"; do
      [[ -f "$c" ]] && ISCC="$c" && break
    done
  fi
  if [[ ! -f "${ISCC:-}" ]]; then
    echo "Manca Inno Setup 6: winget install JRSoftware.InnoSetup (o ISCC=percorso di ISCC.exe)" >&2
    exit 1
  fi
  BRAVE_FORK_TARGET=mini_installer "$ROOT/scripts/build.sh" Release

  # Installazione classica (packaging/windows/lithen.iss) intorno al mini_installer.
  while IFS='=' read -r chiave valore; do
    case "$chiave" in
      NOME | CARTELLA_PROFILO | AUTORI | SITO) printf -v "$chiave" '%s' "${valore%$'\r'}" ;;
    esac
  done < "$ROOT/branding/branding.env"
  SETUP="lithen-$VERSION-$REVISION-setup"
  LAVORO="$ROOT/work/installer-win"
  rm -rf "$LAVORO"
  mkdir -p "$LAVORO" "$DEST"
  # Immagini delle pagine dal logo, a 100%, 150% e 200%: grande a sinistra
  # di benvenuto e fine, piccola in alto nelle altre pagine.
  grandi=() piccole=()
  for scala in 100 150 200; do
    lg=$((164 * scala / 100)) ag=$((314 * scala / 100)) lp=$((55 * scala / 100))
    # magick è un programma Windows: con il prefisso BMP3: Git Bash non
    # converte il percorso, quindi glielo si passa già in forma Windows.
    rsvg-convert -w $((lg * 3 / 4)) -h $((lg * 3 / 4)) "$ROOT/branding/logo.svg" -o "$LAVORO/logo-g.png"
    magick -size "${lg}x${ag}" xc:white "$(cygpath -w "$LAVORO/logo-g.png")" -gravity center -composite \
      -type TrueColor "BMP3:$(cygpath -w "$LAVORO/grande-$scala.bmp")"
    rsvg-convert -w "$lp" -h "$lp" "$ROOT/branding/logo.svg" -o "$LAVORO/logo-p.png"
    magick -size "${lp}x${lp}" xc:white "$(cygpath -w "$LAVORO/logo-p.png")" -gravity center -composite \
      -type TrueColor "BMP3:$(cygpath -w "$LAVORO/piccola-$scala.bmp")"
    grandi+=("$(cygpath -w "$LAVORO/grande-$scala.bmp")")
    piccole+=("$(cygpath -w "$LAVORO/piccola-$scala.bmp")")
  done
  ICONA="$ROOT/work/src/brave/app/theme/brave_origin/win/brave.ico"
  (IFS=,; MSYS_NO_PATHCONV=1 "$ISCC" /Q \
    "/DNome=$NOME" "/DCartella=$CARTELLA_PROFILO" "/DAutori=$AUTORI" "/DSito=$SITO" \
    "/DVersione=$VERSION" "/DRevisione=$REVISION" \
    "/DMiniInstaller=$(cygpath -w "$OUT/mini_installer.exe")" \
    "/DLicenza=$(cygpath -w "$ROOT/LICENSE")" "/DIcona=$(cygpath -w "$ICONA")" \
    "/DImmagineGrande=${grandi[*]}" "/DImmaginePiccola=${piccole[*]}" \
    "/DUscita=$(cygpath -w "$DEST")" "/DNomeFile=$SETUP" \
    "$(cygpath -w "$ROOT/packaging/windows/lithen.iss")")
  SETUP="$SETUP.exe"
  (cd "$DEST" && sha256sum -- "$SETUP" > SHA256SUMS)
  echo "Installer in $DEST:"
  ls -lh "$DEST"
  cat "$DEST/SHA256SUMS"
  exit 0
fi

if [[ ! -x "$OUT/brave" ]]; then
  echo "Manca la build Release: scripts/build.sh Release" >&2
  exit 1
fi

# Stesse patch e stesso marchio della build: i metadati dei pacchetti vengono da qui.
"$ROOT/scripts/apply-patches.sh" > /dev/null
python3 -I "$ROOT/scripts/apply-branding.py"
# Chiave e configurazione del repository: postinst (.deb) e %post (.rpm) le copiano
# in apt e dnf alla prima installazione (patch chromium/0030).
"$ROOT/scripts/repo-config.sh" "$OUT/repository"

# Ninja costruisce solo ciò che serve all'installer; gli script .deb e .rpm si
# lanciano a mano con gli argomenti di GN, perché i nomi di uscita fissati nei
# BUILD.gn hanno la revisione 1 fissa.
"$ROOT/scripts/container.sh" bash -c '
  set -euo pipefail
  cd /work/src
  export PATH=/work/src/brave/vendor/depot_tools:$PATH
  export LITHEN_REVISION="$1"
  # Come pnpm run build (brave/build/commands/lib/config.ts): gli script
  # dell installer importano brave_chromium_utils da brave/script.
  export PYTHONPATH=/work/src/brave/script:/work/src/tools/grit/grit/extern:/work/src/brave/vendor/requests:/work/src/build:/work/src/third_party/depot_tools
  L=//chrome/installer/linux
  autoninja -C out/Release ${L#//}:installer_deps ${L#//}:merge_deb_dependencies ${L#//}:merge_rpm_dependencies
  for t in stable_deb stable_rpm; do
    script=$(gn desc out/Release "$L:$t" script)
    mapfile -t args < <(gn desc out/Release "$L:$t" args)
    (cd out/Release && ../../third_party/cpython3/host/bin/python3 "../../${script#//}" "${args[@]}")
  done
' _ "$REVISION"

PKG="$(sed -n 's/^PACKAGE="\(.*\)"$/\1/p' \
  "$ROOT/work/src/brave/chromium_src/chrome/installer/linux/common/brave-origin/chromium-browser.info")"
DEB="$OUT/${PKG}_${VERSION}-${REVISION}_amd64.deb"
RPM="$OUT/${PKG}-${VERSION}-${REVISION}.x86_64.rpm"
for f in "$DEB" "$RPM"; do
  [[ -f "$f" ]] || { echo "Pacchetto non trovato: $f" >&2; exit 1; }
done

mkdir -p "$DEST"
cp "$DEB" "$RPM" "$DEST/"

# Pacchetto Arch dal .deb, con makepkg sul sistema (serve Arch o derivata).
ARCH_DIR="$DEST/arch"
rm -rf "${ARCH_DIR:?}"
mkdir -p "$ARCH_DIR"
DEB_NAME="$(basename "$DEB")"
ln "$DEST/$DEB_NAME" "$ARCH_DIR/$DEB_NAME"
sed -e "s|@@VERSIONE@@|$VERSION|" -e "s|@@REVISIONE@@|$REVISION|" \
    -e "s|@@DEB@@|$DEB_NAME|g" -e "s|@@SHA256@@|$(sha256sum "$DEB" | cut -d' ' -f1)|" \
    "$ROOT/packaging/arch/PKGBUILD" > "$ARCH_DIR/PKGBUILD"
(cd "$ARCH_DIR" && PKGDEST="$DEST" makepkg -f --nodeps --noconfirm)
rm -rf "${ARCH_DIR:?}/src" "${ARCH_DIR:?}/pkg" "${ARCH_DIR:?}/$DEB_NAME"

(cd "$DEST" && sha256sum -- *.deb *.rpm *.pkg.tar.zst > SHA256SUMS)
echo "Pacchetti in $DEST:"
ls -lh "$DEST"
