#!/usr/bin/env bash
# Applica le patch del fork ai sorgenti. Rilanciarlo non cambia nulla.
#   patches/brave/    si applicano a work/src/brave
#   patches/chromium/ si applicano a work/src
# Si ferma alla prima patch che non si applica e la indica.
#   --continua   prova tutte le patch, elenca quelle in conflitto ed esce con 1
#   --togli      toglie le patch applicate, in ordine inverso (usato da rebase.sh)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODO="${1:-}"
CONFLITTI=()

apply_dir() { # cartella_patch sorgenti
  local patch
  for patch in "$1"/*.patch; do
    [[ -e "$patch" ]] || continue
    if git -C "$2" apply --reverse --check "$patch" 2>/dev/null; then
      echo "già applicata: ${patch##*/}"
    elif git -C "$2" apply --check "$patch" 2>/dev/null; then
      git -C "$2" apply "$patch"
      echo "applicata: ${patch##*/}"
    else
      echo "CONFLITTO: $patch non si applica a $2" >&2
      git -C "$2" apply --check "$patch" >&2 || true
      [[ "$MODO" == "--continua" ]] || exit 1
      CONFLITTI+=("$patch")
    fi
  done
}

remove_dir() { # cartella_patch sorgenti
  local patches=("$1"/*.patch) i
  for ((i = ${#patches[@]} - 1; i >= 0; i--)); do
    [[ -e "${patches[i]}" ]] || continue
    if git -C "$2" apply --reverse --check "${patches[i]}" 2>/dev/null; then
      git -C "$2" apply --reverse "${patches[i]}"
      echo "tolta: ${patches[i]##*/}"
    elif git -C "$2" apply --check "${patches[i]}" 2>/dev/null; then
      echo "non applicata: ${patches[i]##*/}"
    else
      echo "ERRORE: ${patches[i]} non si toglie da $2 (file modificati a mano?)" >&2
      exit 1
    fi
  done
}

if [[ "$MODO" == "--togli" ]]; then
  # Ordine inverso: prima Chromium, poi brave-core.
  remove_dir "$ROOT/patches/chromium" "$ROOT/work/src"
  remove_dir "$ROOT/patches/brave" "$ROOT/work/src/brave"
  exit 0
fi

apply_dir "$ROOT/patches/brave" "$ROOT/work/src/brave"
apply_dir "$ROOT/patches/chromium" "$ROOT/work/src"
if ((${#CONFLITTI[@]})); then
  echo "Patch in conflitto (${#CONFLITTI[@]}):" >&2
  printf '  %s\n' "${CONFLITTI[@]}" >&2
  exit 1
fi
