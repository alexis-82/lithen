#!/usr/bin/env bash
# Prepara accanto al browser i dati di privacy di Brave, da brave/adblock-lists a versione fissata,
# con la struttura usata da brave-core-crx-packager.
#   scripts/fetch-brave-data.sh [Static|Release]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-Static}"
# shellcheck source=/dev/null
source "$ROOT/config/brave-data.env"

OUT="$ROOT/work/src/out/$CONFIG"
BASE="https://raw.githubusercontent.com/brave/adblock-lists/$BRAVE_DATA_COMMIT/brave-lists"

fetch() { # file destinazione
  curl -fsSL --retry 3 -o "$2" "$BASE/$1"
}

manifest() { # cartella nome chiave
  local key_line=""
  [[ -n "$3" ]] && key_line="\"key\": \"$3\", "
  printf '{%s"manifest_version": 2, "name": "%s", "version": "%s"}\n' \
    "$key_line" "$2" "$BRAVE_DATA_VERSION" > "$1/manifest.json"
}

LOCAL="$OUT/afalakplffnnnlkncjhbmahjfjhmlkal"
rm -rf "$LOCAL"
mkdir -p "$LOCAL/1"
manifest "$LOCAL" "Brave Local Data Files Updater" "$LOCAL_DATA_PUBLIC_KEY"
for file in webcompat-exceptions.json debounce.json request-otr.json clean-urls.json \
  clean-urls-permissions.json https-upgrade-exceptions-list.txt \
  localhost-permission-allow-list.txt; do
  fetch "$file" "$LOCAL/1/$file"
done

USER_AGENT="$OUT/nlpaeekllejnmhoonlpcefpfnpbajbpe"
rm -rf "$USER_AGENT"
mkdir -p "$USER_AGENT"
manifest "$USER_AGENT" "Brave User Agent Exceptions" ""
fetch brave-checks.txt "$USER_AGENT/brave-checks.txt"

QUERY_FILTER="$OUT/cemdlagocoimleflkfkjoihojfainiho"
rm -rf "$QUERY_FILTER"
mkdir -p "$QUERY_FILTER"
manifest "$QUERY_FILTER" "Query Filter" ""
fetch query-filter.json "$QUERY_FILTER/query-filter.json"

echo "Dati installati in $OUT, versione $BRAVE_DATA_VERSION"
