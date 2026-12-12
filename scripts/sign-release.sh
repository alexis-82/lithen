#!/usr/bin/env bash
# Firma con la chiave delle release (config/firma.env) e verifica ogni firma con gpgv
# e la sola chiave pubblica distribuita (packaging/chiave-pubblica.asc), come gli utenti.
#   scripts/sign-release.sh [CARTELLA]   SHA256SUMS.asc e .sig dei pacchetti Arch
#                                        (su Windows solo SHA256SUMS.asc dell'installer)
#                                        (predefinita: work/dist/<versione>-<revisione>)
#   scripts/sign-release.sh --inrelease FILE   InRelease di apt accanto a FILE (Release)
#   scripts/sign-release.sh --asc FILE         FILE.asc in chiaro (repomd.xml.asc di dnf)
#   scripts/sign-release.sh --sig FILE         FILE.sig binaria (database e pacchetti pacman)
#   scripts/sign-release.sh --update FILE      FILE.sig Ed25519 grezza (64 byte) del manifesto
#                                              update.json, con la chiave di chiavi/
# La passphrase della sottochiave la chiede gpg-agent, quella della chiave Ed25519 openssl
# (in Git Bash lo script, una volta sola; oppure dalla variabile LITHEN_UPDATE_PASS).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/firma.env"
PUBBLICA="$ROOT/packaging/chiave-pubblica.asc"
# Chiave del manifesto di aggiornamento (docs/chiave-gpg.md): separata dalla GPG, perché
# il browser verifica la firma grezza con ED25519_verify di BoringSSL.
UPDATE_PRIVATA="${UPDATE_PRIVATA:-$ROOT/chiavi/lithen-update-ed25519.pem}"
UPDATE_PUBBLICA="$ROOT/packaging/chiave-update-ed25519.pub"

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

update() {
  [[ -f "$UPDATE_PRIVATA" ]] || { echo "manca $UPDATE_PRIVATA" >&2; exit 1; }
  # In Git Bash l'openssl di Windows non riesce a chiedere la passphrase nel
  # terminale (resta fermo senza scrivere nulla): la chiede lo script.
  if [[ "$(uname -s)" == MINGW* && -z "${LITHEN_UPDATE_PASS:-}" ]]; then
    read -rsp "Passphrase della chiave Ed25519: " LITHEN_UPDATE_PASS; echo >&2
    export LITHEN_UPDATE_PASS
  fi
  if [[ -n "${LITHEN_UPDATE_PASS:-}" ]]; then
    openssl pkeyutl -sign -rawin -inkey "$UPDATE_PRIVATA" -passin env:LITHEN_UPDATE_PASS \
      -in "$1" -out "$1.sig"
  else
    openssl pkeyutl -sign -rawin -inkey "$UPDATE_PRIVATA" -in "$1" -out "$1.sig"
  fi
  openssl pkeyutl -verify -rawin -pubin -inkey "$UPDATE_PUBBLICA" -in "$1" -sigfile "$1.sig" > /dev/null
  echo "firmato: $1.sig"
}

case "${1:-}" in
  --inrelease) inrelease "${2:?file Release}" ;;
  --asc) asc "${2:?file}" ;;
  --sig) sig "${2:?file}" ;;
  --update) update "${2:?file}" ;;
  -*) echo "opzione sconosciuta: $1" >&2; exit 1 ;;
  *)
    # shellcheck source=/dev/null
    source "$ROOT/config/version.env"
    DIR="${1:-$ROOT/work/dist/${BRAVE_CORE_TAG#v}-$LITHEN_REVISION}"
    [[ -f "$DIR/SHA256SUMS" ]] || { echo "manca $DIR/SHA256SUMS: scripts/package.sh" >&2; exit 1; }
    (cd "$DIR" && sha256sum --quiet -c SHA256SUMS)
    asc "$DIR/SHA256SUMS"
    for p in "$DIR"/*.pkg.tar.zst; do
      if [[ -e "$p" ]]; then sig "$p"; fi
    done
    ;;
esac
