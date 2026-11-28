#!/usr/bin/env bash
# Firma con la chiave delle release (config/firma.env) e verifica ogni firma con gpgv
# e la sola chiave pubblica distribuita (packaging/chiave-pubblica.asc), come gli utenti.
#   scripts/sign-release.sh [CARTELLA]   SHA256SUMS.asc e .sig dei pacchetti Arch
#                                        (predefinita: work/dist/<versione>-<revisione>)
#   scripts/sign-release.sh --inrelease FILE   InRelease di apt accanto a FILE (Release)
#   scripts/sign-release.sh --asc FILE         FILE.asc in chiaro (repomd.xml.asc di dnf)
#   scripts/sign-release.sh --sig FILE         FILE.sig binaria (database e pacchetti pacman)
# La passphrase della sottochiave la chiede gpg-agent.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/firma.env"
PUBBLICA="$ROOT/packaging/chiave-pubblica.asc"

# gpgv vuole un portachiavi binario: lo si ricava dalla chiave pubblica del repository,
# così una firma fatta con una chiave diversa da quella distribuita non passa.
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
gpg --dearmor < "$PUBBLICA" > "$TMP/portachiavi.gpg"

firma() { gpg --yes --local-user "$LITHEN_GPG_KEY" --digest-algo SHA512 "$@"; }
verifica() { gpgv --quiet --keyring "$TMP/portachiavi.gpg" "$@"; }

inrelease() {
  local f="$1" out
  out="$(dirname "$f")/InRelease"
  firma --clearsign --output "$out" "$f"
  verifica "$out"
  echo "firmato: $out"
}

asc() {
  firma --armor --detach-sign --output "$1.asc" "$1"
  verifica "$1.asc" "$1"
  echo "firmato: $1.asc"
}

sig() {
  firma --detach-sign --output "$1.sig" "$1"
  verifica "$1.sig" "$1"
  echo "firmato: $1.sig"
}

case "${1:-}" in
  --inrelease) inrelease "${2:?file Release}" ;;
  --asc) asc "${2:?file}" ;;
  --sig) sig "${2:?file}" ;;
  -*) echo "opzione sconosciuta: $1" >&2; exit 1 ;;
  *)
    # shellcheck source=/dev/null
    source "$ROOT/config/version.env"
    DIR="${1:-$ROOT/work/dist/${BRAVE_CORE_TAG#v}-$LITHEN_REVISION}"
    [[ -f "$DIR/SHA256SUMS" ]] || { echo "manca $DIR/SHA256SUMS: scripts/package.sh" >&2; exit 1; }
    (cd "$DIR" && sha256sum --quiet -c SHA256SUMS)
    asc "$DIR/SHA256SUMS"
    for p in "$DIR"/*.pkg.tar.zst; do
      [[ -e "$p" ]] && sig "$p"
    done
    ;;
esac
