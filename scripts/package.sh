#!/usr/bin/env bash
# Pacchetti .deb, .rpm e Arch dalla build Release, con i dati del fork accanto al binario.
#   scripts/package.sh
# Prima: scripts/build.sh Release e gli script dei dati (fetch-components.py,
# fetch-brave-data.sh, fetch-adblock-resources.sh, install-dictionaries.sh) su Release.
# Usa il target dell'installer di Chromium con gli argomenti della build già fatta,
# quindi non ricompila: crea solo i pacchetti (circa 10 minuti, compressione xz).
# Uscita: work/dist/<versione>-<revisione>/ con i pacchetti, il PKGBUILD in arch/ e SHA256SUMS.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/work/src/out/Release"
# shellcheck source=/dev/null
source "$ROOT/config/version.env"
VERSION="${BRAVE_CORE_TAG#v}"
REVISION="$LITHEN_REVISION"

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

DEST="$ROOT/work/dist/$VERSION-$REVISION"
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
