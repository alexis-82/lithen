#!/usr/bin/env bash
# Costruisce nel container la libreria degli script di Shields, da versioni fissate,
# e la mette accanto al browser con le liste di config/adblock-liste/.
#   scripts/fetch-adblock-resources.sh [Static|Release]
# Su Windows non c'è il container senza rete in cui gira il codice di uBlock:
# resources.json (uguale per tutte le piattaforme) si genera su Linux e si copia
# in work/adblock-resources/resources.json, o si indica con LITHEN_RESOURCES_JSON.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-Static}"
# shellcheck source=/dev/null
source "$ROOT/config/adblock-resources.env"
# shellcheck source=host.sh
source "$ROOT/scripts/host.sh"

WORK="$ROOT/work/adblock-resources"
DEST="$ROOT/work/src/out/$CONFIG/fork_adblock"
mkdir -p "$WORK" "$DEST"

if ((HOST_WINDOWS)); then
  rm -rf "${DEST:?}/liste"
  install -m 644 -D -t "$DEST/liste" "$ROOT"/config/adblock-liste/*
  echo "Liste installate in $DEST/liste"
  SORGENTE="${LITHEN_RESOURCES_JSON:-$WORK/resources.json}"
  if [[ ! -f "$SORGENTE" ]]; then
    cat >&2 <<EOF
Manca resources.json, la libreria degli script di Shields.
Su Windows non si genera: copialo dal PC Linux, dove questo script lo crea in
work/adblock-resources/resources.json (o work/src/out/<CONFIG>/fork_adblock/),
in $WORK/resources.json, oppure indicalo con LITHEN_RESOURCES_JSON=percorso.
EOF
    exit 1
  fi
  install -m 644 "$SORGENTE" "$DEST/resources.json"
  echo "Libreria installata in $DEST (da $SORGENTE)"
  exit 0
fi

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
