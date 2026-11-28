#!/usr/bin/env bash
# Scarica brave-core sul tag fissato in work/src/brave. Rilanciarlo non cambia nulla.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../config/version.env
source "$ROOT/config/version.env"
DEST="$ROOT/work/src/brave"
REPO=https://github.com/brave/brave-core.git

if [[ ! -d "$DEST/.git" ]]; then
  mkdir -p "$(dirname "$DEST")"
  git clone --depth 1 --branch "$BRAVE_CORE_TAG" "$REPO" "$DEST"
else
  current="$(git -C "$DEST" describe --tags --exact-match 2>/dev/null || true)"
  if [[ "$current" != "$BRAVE_CORE_TAG" ]]; then
    echo "work/src/brave è su '${current:-commit senza tag}', non su $BRAVE_CORE_TAG: usa scripts/rebase.sh" >&2
    exit 1
  fi
fi

echo "brave-core su $BRAVE_CORE_TAG"
