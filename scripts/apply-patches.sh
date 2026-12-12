#!/usr/bin/env bash
# Applica le patch del fork ai sorgenti. Rilanciarlo non cambia nulla.
#   patches/brave/    si applicano a work/src/brave
#   patches/chromium/ si applicano a work/src
# Si ferma alla prima patch che non si applica e la indica.
#   --continua   prova tutte le patch, elenca quelle in conflitto ed esce con 1
#   --togli      toglie le patch applicate, in ordine inverso (usato da rebase.sh)
#   --ripristina per le patch che non si applicano e non risultano applicate (di
#                solito perché nei sorgenti c'è una loro versione precedente) riporta
#                all'originale del tag i file che toccano, poi applica tutto. Gli altri
#                file non cambiano; se una patch non si applica neanche sui file
#                originali, è un conflitto vero e ci si ferma come sempre.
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

# File toccati da una patch (lato a e lato b, senza /dev/null).
file_della_patch() {
  sed -n -e 's|^--- a/||p' -e 's|^+++ b/||p' "$1" | sed 's/\t.*$//' | sort -u
}

ripristina_dir() { # cartella_patch sorgenti; stampa il numero di patch ripristinate
  local patch f bp n=0
  for patch in "$1"/*.patch; do
    [[ -e "$patch" ]] || continue
    git -C "$2" apply --reverse --check "$patch" 2>/dev/null && continue
    git -C "$2" apply --check "$patch" 2>/dev/null && continue
    echo "ripristino i file di ${patch##*/}:" >&2
    while read -r f; do
      [[ -n "$f" ]] || continue
      if git -C "$2" ls-files --error-unmatch -- "$f" > /dev/null 2>&1; then
        git -C "$2" checkout HEAD -- "$f"
        echo "  originale: $f" >&2
        # In work/src l'originale è quello di Chromium, senza la patch di Brave
        # sullo stesso file: va rimessa, altrimenti il file perde le modifiche di
        # Brave (successo con sync_service_factory.cc: SyncService non di Brave).
        bp="$2/brave/patches/$(tr / - <<< "$f").patch"
        if [[ -f "$bp" ]]; then
          git -C "$2" apply "$bp"
          echo "  patch di Brave riapplicata: ${bp##*/}" >&2
        fi
      elif [[ -e "$2/$f" ]]; then
        # File creato dalla versione precedente della patch: non è nel tag.
        rm -f -- "$2/$f"
        echo "  tolto (nuovo): $f" >&2
      fi
    done < <(file_della_patch "$patch")
    n=$((n + 1))
  done
  echo "$n"
}

if [[ "$MODO" == "--ripristina" ]]; then
  # Un file ripristinato può togliere anche una patch precedente già applicata:
  # dopo ogni giro si riapplica e si ricontrolla, al massimo 5 giri. Un conflitto
  # vero resta tale e lo segnala l'applicazione normale qui sotto.
  for giro in 1 2 3 4 5; do
    nb="$(ripristina_dir "$ROOT/patches/brave" "$ROOT/work/src/brave")"
    nc="$(ripristina_dir "$ROOT/patches/chromium" "$ROOT/work/src")"
    ((nb + nc)) || break
    echo "giro $giro: $((nb + nc)) patch con i file ripristinati, riapplico" >&2
    MODO=--continua
    apply_dir "$ROOT/patches/brave" "$ROOT/work/src/brave" >&2
    apply_dir "$ROOT/patches/chromium" "$ROOT/work/src" >&2
    CONFLITTI=()
  done
  MODO=
fi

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
