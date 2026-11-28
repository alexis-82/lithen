#!/usr/bin/env bash
# Costruisce nel container la libreria degli script di Shields, da versioni fissate,
# e la mette accanto al browser con le liste di config/adblock-liste/.
#   scripts/fetch-adblock-resources.sh [Static|Release]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-Static}"
# shellcheck source=/dev/null
source "$ROOT/config/adblock-resources.env"

WORK="$ROOT/work/adblock-resources"
DEST="$ROOT/work/src/out/$CONFIG/fork_adblock"
mkdir -p "$WORK" "$DEST"

curl -fsSL --retry 3 -o "$WORK/brave-resources.json" \
  "https://raw.githubusercontent.com/brave/adblock-resources/$ADBLOCK_RESOURCES_COMMIT/dist/resources.json"
echo "$ADBLOCK_RESOURCES_SHA256  $WORK/brave-resources.json" | sha256sum -c --quiet -

if [[ ! -d "$WORK/uBlock/.git" ]]; then
  git clone --quiet --depth 1 --branch "$UBLOCK_TAG" \
    https://github.com/gorhill/uBlock.git "$WORK/uBlock"
fi
actual="$(git -C "$WORK/uBlock" rev-parse HEAD)"
if [[ "$actual" != "$UBLOCK_COMMIT" ]]; then
  echo "uBlock: commit $actual diverso da quello fissato $UBLOCK_COMMIT" >&2
  exit 1
fi

cp "$ROOT/scripts/build-adblock-resources.mjs" "$WORK/build.mjs"
# Il codice di uBlock gira solo nel container e senza rete.
BRAVE_FORK_NETWORK=none "$ROOT/scripts/container.sh" node /work/adblock-resources/build.mjs \
  /work/adblock-resources/uBlock \
  /work/adblock-resources/brave-resources.json \
  /work/adblock-resources/resources.json

install -m 644 "$WORK/resources.json" "$DEST/resources.json"
# Liste di filtri incluse nella release (caricate da brave/0001, senza download).
rm -rf "${DEST:?}/liste"
install -m 644 -D -t "$DEST/liste" "$ROOT"/config/adblock-liste/*
echo "Libreria installata in $DEST"
