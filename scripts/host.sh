# Rileva l'host di build. Da includere con `source`, non da eseguire.
#   HOST_WINDOWS  1 in Git Bash su Windows (niente container), 0 su Linux (container)
#   PYTHON        interprete da usare negli script del fork
# Su Windows `python3` è spesso l'alias del Microsoft Store, che non esegue nulla.
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) HOST_WINDOWS=1 PYTHON=python ;;
  *) HOST_WINDOWS=0 PYTHON=python3 ;;
esac

# Prove con il browser (tests/): cartella dei profili, binario e avvio.
# Su Linux il browser gira in bwrap con /etc/brave nascosta (policy di sistema);
# su Windows le policy stanno nel registro e i percorsi vanno passati come C:/...
_RADICE_FORK="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if ((HOST_WINDOWS)); then
  PROVE_PREDEFINITA="$_RADICE_FORK/work/prove"
  BIN_PREDEFINITO="$_RADICE_FORK/work/src/out/Static/lithen.exe"
else
  PROVE_PREDEFINITA=/tmp/brave-fork-prove
  BIN_PREDEFINITO="$_RADICE_FORK/work/src/out/Static/brave"
fi

# Percorso come lo vuole il browser (C:/... su Windows, invariato su Linux).
percorso_nativo() { if ((HOST_WINDOWS)); then cygpath -m "$1"; else printf '%s' "$1"; fi; }

# esegui_browser BIN ARGOMENTI...: da lanciare con & dal chiamante. Con exec il
# PID di $! è quello del browser (o di bwrap), quindi kill e wait lo raggiungono.
esegui_browser() {
  local bin="$1" a
  shift
  if ((HOST_WINDOWS)); then
    local argomenti=()
    for a in "$@"; do
      if [[ "$a" == --*=/* ]]; then argomenti+=("${a%%=*}=$(cygpath -m "${a#*=}")")
      else argomenti+=("$a"); fi
    done
    MSYS_NO_PATHCONV=1 exec "$bin" "${argomenti[@]}"
  else
    exec bwrap --die-with-parent --dev-bind / / --tmpfs /etc/brave -- "$bin" "$@"
  fi
}

# chiudi_schede PORTA: chiusura normale, come dalla finestra (DevTools). Riprova
# finché il browser risponde: una scheda aperta durante la chiusura lo terrebbe vivo.
chiudi_schede() {
  local tentativo
  for tentativo in 1 2 3 4 5; do
    curl -s --max-time 3 "http://127.0.0.1:$1/json/version" > /dev/null || return 0
    curl -s --max-time 5 "http://127.0.0.1:$1/json/list" | "$PYTHON" -I -c "
import json, sys, urllib.request
for p in json.load(sys.stdin):
    if p['type'] == 'page':
        try:
            urllib.request.urlopen('http://127.0.0.1:$1/json/close/' + p['id']).read()
        except OSError:
            pass
" 2>/dev/null
    timeout 3 tail -f /dev/null
  done
}

# processi_browser CARTELLA: processi del browser con un profilo sotto CARTELLA.
processi_browser() {
  if ((HOST_WINDOWS)); then
    powershell.exe -NoProfile -NonInteractive -Command "@(Get-CimInstance Win32_Process -Filter \"Name='$(basename "$BIN_PREDEFINITO")'\" | Where-Object { \$_.CommandLine -like '*user-data-dir=$(cygpath -m "$1")*' }).Count" | tr -d '\r'
  else
    pgrep -fc -- "user-data-dir=$1" || true
  fi
}

# Picco di memoria in uso su tutto il sistema durante un comando, solo Windows:
# /usr/bin/time -v non esiste e typeperf vuole i nomi dei contatori nella lingua
# di Windows ("\Memoria\Byte vincolati" in italiano), quindi si campiona la RAM
# fisica occupata con CIM ogni 30 s. Valore in MB nel file indicato.
#   misura_ram_avvia FILE ; ... ; misura_ram_ferma FILE  (stampa il picco)
misura_ram_avvia() {
  local file_win
  file_win="$(cygpath -w "$1")"
  rm -f "$1" "$1.stop"
  powershell.exe -NoProfile -NonInteractive -Command "
    \$max = 0
    while (-not (Test-Path '$file_win.stop')) {
      \$o = Get-CimInstance Win32_OperatingSystem
      \$mb = [int](((\$o.TotalVisibleMemorySize - \$o.FreePhysicalMemory)) / 1024)
      if (\$mb -gt \$max) { \$max = \$mb; Set-Content -Path '$file_win' -Value \$max }
      Start-Sleep -Seconds 30
    }" &
  MISURA_RAM_PID=$!
}

misura_ram_ferma() {
  touch "$1.stop"
  wait "$MISURA_RAM_PID" 2>/dev/null || true
  rm -f "$1.stop"
  echo "Picco di RAM in uso sul sistema: $(tr -d '\r' < "$1" 2>/dev/null || echo '?') MB"
}
