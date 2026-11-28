#!/usr/bin/env bash
# Scarica Chromium e le dipendenze senza cronologia git, poi installa nel container
# i pacchetti di build e salva l'immagine aggiornata. Passi lunghi, rilanciabile.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${BRAVE_FORK_IMAGE:-localhost/brave-fork-build}"

"$ROOT/scripts/container.sh" bash -c 'cd /work/src/brave && pnpm run init --no-history'

name="brave-fork-deps-$$"
podman run --name "$name" --user root -v "$ROOT/work:/work" -w /work/src "$IMAGE" \
  bash -c 'apt-get update && apt-get install -y --no-install-recommends sudo && ./build/install-build-deps.sh --no-prompt --no-chromeos-fonts && rm -rf /var/lib/apt/lists/*'
podman commit "$name" "$IMAGE"
podman rm "$name"

du -sh "$ROOT/work"
