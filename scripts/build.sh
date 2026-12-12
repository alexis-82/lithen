#!/usr/bin/env bash
# Compila, registrando durata e picco di memoria: su Linux nel container, su
# Windows (Git Bash) direttamente con Visual Studio.
#   scripts/build.sh [Static|Release]
# Variabili: BRAVE_FORK_JOBS (default 3 su Linux, dove su 4 core lascia reattivo
# il desktop; su Windows i thread meno uno); BRAVE_FORK_TARGET (target di ninja,
# default brave); BRAVE_FORK_REVISION (revisione al posto di quella di
# config/version.env, solo per le prove).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=host.sh
source "$ROOT/scripts/host.sh"
CONFIG="${1:-Static}"
if ((HOST_WINDOWS)); then
  JOBS="${BRAVE_FORK_JOBS:-$(($(nproc) > 1 ? $(nproc) - 1 : 1))}"
else
  JOBS="${BRAVE_FORK_JOBS:-3}"
fi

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
# Revisione del fork per l'avviso di nuova release (brave/browser/lithen_update).
# shellcheck source=/dev/null
source "$ROOT/config/version.env"
# BRAVE_FORK_REVISION: solo per le prove dell'aggiornamento (una build con revisione
# piu' bassa di quella pubblicata), senza cambiare config/version.env. Cambia solo la
# revisione confrontata con il manifesto: la pagina "Informazioni" mostra quella di
# version.env, scritta nei sorgenti da apply-branding.py.
LITHEN_REVISION="${BRAVE_FORK_REVISION:-$LITHEN_REVISION}"
gn_args+=("--gn=lithen_revision:$LITHEN_REVISION")
# Target diverso da quello predefinito (brave), per esempio mini_installer da
# package.sh: stessi argomenti di GN, quindi non ricompila il resto.
if [[ -n "${BRAVE_FORK_TARGET:-}" ]]; then
  gn_args+=("--target=$BRAVE_FORK_TARGET")
fi

"$ROOT/scripts/apply-patches.sh"
"$PYTHON" -I "$ROOT/scripts/apply-branding.py"
if ((HOST_WINDOWS)); then
  # Il sync di Brave scrive la versione di Brave in chrome/VERSION lanciando
  # "python3", che su Windows è l'alias del Microsoft Store e non fa nulla: la
  # build risulterebbe 1.100.0 (controllo degli aggiornamenti, versione del file).
  # Stessi comandi con l'interprete giusto (update come il sync, gen come
  # l'hook di gclient che scrive brave/build/version.gni, da cui il browser
  # legge la propria versione); non riscrivono file già corretti.
  "$PYTHON" "$ROOT/work/src/brave/build/util/version.py" update \
    "$(cygpath -w "$ROOT/work/src/chrome/VERSION")" \
    --brave-version "${BRAVE_CORE_TAG#v}"
  "$PYTHON" "$ROOT/work/src/brave/build/util/version.py" gen \
    "$(cygpath -w "$ROOT/work/src/chrome/VERSION")"
fi
if [ "$CONFIG" = Release ]; then
  # Con ThinLTO GN vieta concurrent_links esplicito: lo calcola dalla RAM
  # (10-12 GB per link, quindi uno alla volta su questa macchina).
  grep -v '^concurrent_links=' "$ROOT/config/brave.env" > "$ROOT/work/src/brave/.env"
  # Profilo PGO indicato da chrome/build/linux.pgo.txt (win64.pgo.txt su Windows,
  # cambia a ogni versione di Chromium). Il sync non lo scarica (checkout_pgo_profiles
  # è falso fuori dalla CI di Brave); lo script non riscarica un profilo già presente.
  if ((HOST_WINDOWS)); then
    (
      export PATH="$ROOT/work/src/third_party/depot_tools:$PATH"
      cd "$ROOT/work/src"
      "$PYTHON" tools/update_pgo_profiles.py --target=win64 update \
        --gs-url-base=chromium-optimization-profiles/pgo_profiles
      "$PYTHON" v8/tools/builtins-pgo/download_profiles.py download \
        --depot-tools third_party/depot_tools --check-v8-revision
    )
  else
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
  fi
else
  cp "$ROOT/config/brave.env" "$ROOT/work/src/brave/.env"
fi

if ((HOST_WINDOWS)); then
  # Niente /usr/bin/time: durata da bash, picco di RAM campionato (host.sh).
  # MSYS_NO_PATHCONV: Git Bash non deve riscrivere gli argomenti come percorsi.
  RAM="$ROOT/work/build-ram-$CONFIG.txt"
  misura_ram_avvia "$RAM"
  inizio=$SECONDS
  stato=0
  (cd "$ROOT/work/src/brave" && MSYS_NO_PATHCONV=1 pnpm run build "$CONFIG" "${gn_args[@]}" "--ninja=j:$JOBS") || stato=$?
  durata=$((SECONDS - inizio))
  misura_ram_ferma "$RAM"
  printf 'Durata della compilazione: %d h %d min (uscita %d)\n' $((durata / 3600)) $((durata % 3600 / 60)) "$stato"
  exit "$stato"
fi

exec "$ROOT/scripts/container.sh" bash -c '
  cd /work/src/brave
  /usr/bin/time -v pnpm run build "$@"
' _ "$CONFIG" "${gn_args[@]}" "--ninja=j:$JOBS"
