#!/usr/bin/env bash
# Esegue un comando nel container di build, con work/ montata in /work.
#   scripts/container.sh --build          crea l'immagine
#   scripts/container.sh [--root] CMD...  esegue CMD (default: shell)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${BRAVE_FORK_IMAGE:-localhost/brave-fork-build}"
# Lascia memoria al desktop; il totale include lo swap.
MEMORY="${BRAVE_FORK_MEMORY:-13g}"
MEMORY_SWAP="${BRAVE_FORK_MEMORY_SWAP:-25g}"

if [[ "${1:-}" == "--build" ]]; then
  exec podman build -t "$IMAGE" -f "$ROOT/Containerfile" "$ROOT"
fi

# Utente esplicito: l'immagine salvata da init-sources.sh ha root come predefinito.
user_args=(--userns=keep-id --user "$(id -u):$(id -g)")
if [[ "${1:-}" == "--root" ]]; then
  user_args=(--user root)
  shift
fi

mkdir -p "$ROOT/work/home"
tty_args=(-i)
[[ -t 0 && -t 1 ]] && tty_args=(-it)

if (($# == 0)); then
  set -- bash
fi

exec podman run --rm "${tty_args[@]}" "${user_args[@]}" \
  --network "${BRAVE_FORK_NETWORK:-pasta}" \
  --memory "$MEMORY" --memory-swap "$MEMORY_SWAP" \
  -e HOME=/work/home \
  -v "$ROOT/work:/work" \
  -v "$ROOT/config:/fork-config:ro" \
  -w /work \
  "$IMAGE" "$@"
