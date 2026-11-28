#!/usr/bin/env bash
# Copia accanto al browser i dizionari del correttore inclusi nella release,
# presi già compilati dai sorgenti di Chromium (third_party/hunspell_dictionaries),
# con i loro file di licenza. Il browser non scarica dizionari (patch chromium/0015).
#   scripts/install-dictionaries.sh [Static|Release]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-Static}"
SRC="$ROOT/work/src/third_party/hunspell_dictionaries"
DEST="$ROOT/work/src/out/$CONFIG/dictionaries"

# Lingue incluse (scelta dell'utente del 2026-11-06): file .bdic, sorgente hunspell
# e README di licenza. Più dizionari sono sotto GPL: i sorgenti (.aff, .dic,
# .dic_delta), cioè la forma da modificare, viaggiano con il pacchetto.
# Il numero di versione del .bdic cambia con Chromium (spellcheck_common.cc):
# il file si cerca per lingua.
DIZIONARI=(
  "it-IT it_IT"
  "en-US en_US"
  "en-GB en_GB"
  "fr-FR fr_FR"
  "de-DE de_DE_neu"
  "es-ES es_ES"
)

[[ -d "$SRC" ]] || { echo "sorgenti dei dizionari non trovati: $SRC" >&2; exit 1; }
rm -rf "${DEST:?}"
mkdir -p "$DEST/licenze" "$DEST/sorgenti"
for voce in "${DIZIONARI[@]}"; do
  read -r lingua base <<< "$voce"
  trovati=("$SRC/$lingua"-[0-9]*-[0-9]*.bdic)
  [[ ${#trovati[@]} -eq 1 && -f "${trovati[0]}" ]] || { echo "dizionario $lingua: attesi 1 file, trovati: ${trovati[*]}" >&2; exit 1; }
  install -m 644 "${trovati[0]}" "$DEST/${trovati[0]##*/}"
  install -m 644 "$SRC/README_$base.txt" "$DEST/licenze/README_$base.txt"
  for est in aff dic dic_delta; do
    [[ -f "$SRC/$base.$est" ]] && install -m 644 "$SRC/$base.$est" "$DEST/sorgenti/$base.$est"
  done
done
for f in README.chromium LICENSE COPYING COPYING.GPL3 COPYING.LESSER COPYING.LGPL COPYING.MIT COPYING.MPL; do
  install -m 644 "$SRC/$f" "$DEST/licenze/$f"
done
echo "Dizionari installati in $DEST: ${#DIZIONARI[@]}"
