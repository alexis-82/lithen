#!/usr/bin/env bash
# Scarica Chromium e le dipendenze senza cronologia git, poi installa nel container
# i pacchetti di build e salva l'immagine aggiornata. Passi lunghi, rilanciabile.
# Su Windows (Git Bash) solo il download, senza container: target_os vale win
# perché Brave lo ricava dal sistema, e i programmi di build sono i prerequisiti
# di docs/build-windows.md.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${BRAVE_FORK_IMAGE:-localhost/brave-fork-build}"
# shellcheck source=host.sh
source "$ROOT/scripts/host.sh"

if ((HOST_WINDOWS)); then
  inizio=$SECONDS
  (cd "$ROOT/work/src/brave" && pnpm run init --no-history)
  durata=$((SECONDS - inizio))
  printf 'Durata: %d h %d min\n' $((durata / 3600)) $((durata % 3600 / 60))
  du -sh "$ROOT/work"
  exit 0
fi

"$ROOT/scripts/container.sh" bash -c 'cd /work/src/brave && pnpm run init --no-history'

name="brave-fork-deps-$$"
podman run --name "$name" --user root -v "$ROOT/work:/work" -w /work/src "$IMAGE" \
  bash -c 'apt-get update && apt-get install -y --no-install-recommends sudo && ./build/install-build-deps.sh --no-prompt --no-chromeos-fonts && rm -rf /var/lib/apt/lists/*'
podman commit "$name" "$IMAGE"
podman rm "$name"

du -sh "$ROOT/work"
