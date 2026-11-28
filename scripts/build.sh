#!/usr/bin/env bash
# Compila nel container, registrando durata e picco di memoria.
#   scripts/build.sh [Static|Release]
# Variabile: BRAVE_FORK_JOBS (default 3, su 4 core lascia reattivo il desktop).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-Static}"
JOBS="${BRAVE_FORK_JOBS:-3}"

case "$CONFIG" in
  Static)
    # Senza simboli: meno disco e meno RAM al link. Serve solo per lo sviluppo.
    gn_args=(--gn=symbol_level:0)
    ;;
  Release)
    # Senza simboli: i crash report sono spenti e su 15 GB di RAM il link con
    # LTO e simboli rischia di non starci.
    # PGO con il profilo di Chromium, come le release di Brave: Brave lo spegne
    # (chrome_pgo_phase=0) se manca is_brave_release_build=1, che però cambia
    # anche altro (id mojom casuali, icone, sync dei profili). Le --gn vincono.
    gn_args=(--gn=symbol_level:0 --gn=use_debug_fission:false --gn=chrome_pgo_phase:2)
    ;;
  *)
    echo "Configurazione non supportata: $CONFIG" >&2
    exit 2
    ;;
esac

"$ROOT/scripts/apply-patches.sh"
python3 -I "$ROOT/scripts/apply-branding.py"
if [ "$CONFIG" = Release ]; then
  # Con ThinLTO GN vieta concurrent_links esplicito: lo calcola dalla RAM
  # (10-12 GB per link, quindi uno alla volta su questa macchina).
  grep -v '^concurrent_links=' "$ROOT/config/brave.env" > "$ROOT/work/src/brave/.env"
  # Profilo PGO indicato da chrome/build/linux.pgo.txt (cambia a ogni versione di
  # Chromium). Il sync non lo scarica (checkout_pgo_profiles è falso fuori dalla
  # CI di Brave); lo script non riscarica un profilo già presente.
  "$ROOT/scripts/container.sh" bash -c '
    export PATH=/work/src/third_party/depot_tools:$PATH
    cd /work/src
    python3 tools/update_pgo_profiles.py --target=linux update \
      --gs-url-base=chromium-optimization-profiles/pgo_profiles
    # Profili dei builtin di V8, richiesti dalle build ufficiali: stesso hook
    # del DEPS di Chromium, legato anche questo a checkout_pgo_profiles.
    python3 v8/tools/builtins-pgo/download_profiles.py download \
      --depot-tools third_party/depot_tools --check-v8-revision
  '
else
  cp "$ROOT/config/brave.env" "$ROOT/work/src/brave/.env"
fi

exec "$ROOT/scripts/container.sh" bash -c '
  cd /work/src/brave
  /usr/bin/time -v pnpm run build "$@"
' _ "$CONFIG" "${gn_args[@]}" "--ninja=j:$JOBS"
