#!/usr/bin/env bash
# Copia nel repository pubblico solo i file che portano da Brave al fork, presi
# dall'ultimo commit (non dai file modificati e non committati), e ne fa un commit.
#   scripts/esporta-pubblico.sh "messaggio del commit"
# Variabile: PUBBLICO (clone del repository pubblico, predefinito ../lithen).
# Restano fuori note di lavoro (.claude/), documentazione (docs/) e sito (site/).
# Elenco di inclusione, non di esclusione: una cartella nuova non diventa pubblica
# finché non viene aggiunta qui. Il push resta a mano.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PUBBLICO="${PUBBLICO:-$(dirname "$ROOT")/lithen}"
MSG="${1:?messaggio del commit}"
INCLUSI=(.gitattributes .gitignore Containerfile LICENSE NOTICE README.md
         branding config packaging patches scripts tests)

[[ -d "$PUBBLICO/.git" ]] || { echo "manca il clone pubblico in $PUBBLICO" >&2; exit 1; }
[[ -z "$(git -C "$PUBBLICO" status --porcelain)" ]] || { echo "$PUBBLICO ha modifiche non committate" >&2; exit 1; }

# Si svuota il clone (tranne .git) e si riestrae: così i file tolti qui spariscono anche là.
git -C "$PUBBLICO" rm -rq --ignore-unmatch .
git -C "$ROOT" archive HEAD -- "${INCLUSI[@]}" | tar -x -C "$PUBBLICO"
git -C "$PUBBLICO" add -A

if git -C "$PUBBLICO" diff --cached --quiet; then
  echo "nessuna modifica da esportare"
  exit 0
fi
git -C "$PUBBLICO" commit -q -m "$MSG"
git -C "$PUBBLICO" log --oneline -1
git -C "$PUBBLICO" show --stat --format= HEAD | tail -1
echo "push: git -C $PUBBLICO push"
