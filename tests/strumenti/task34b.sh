#!/usr/bin/env bash
# Avviso di nuova release (Task 34b, Windows Task 46): manifesto servito da un server
# locale con --lithen-update-url. Esito dal registro del server, dal log del browser
# e dal Local State dopo la chiusura.
#   bash tests/strumenti/task34b.sh [scenario...]
# Scenari: uguale alterato irraggiungibile spento nuovo (predefiniti: i primi quattro).
# "nuovo" si aspetta l'avviso: va lanciato su una build con revisione più bassa di
# quella del manifesto pubblicato (es. lithen_revision 2 contro la -3).
#
# Manifesti con la voce "windows" (Task 46), che vanno firmati con la chiave vera:
#   bash tests/strumenti/task34b.sh prepara-windows   scrive i manifesti non firmati
#   for f in work/prove/task46-manifesti/*/update.json; do scripts/sign-release.sh --update "$f"; done
#   bash tests/strumenti/task34b.sh firmati           li prova tutti
# Pulsante "Aggiorna" (Task 47): prepara-installa, firma di work/prove/task47-manifesto/update.json, installa.
# Atteso: avviso solo per "nuovo"; per gli altri nessun avviso.
set -u
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../scripts/host.sh
source "$S/../../scripts/host.sh"
P="${BRAVE_FORK_PROVE:-$PROVE_PREDEFINITA}"
T=$P/task34b
MANIFESTI=$P/task46-manifesti
BIN="${BIN:-$BIN_PREDEFINITO}"
PORTA_HTTP=8734
SITO=https://www.lithen.it/update
pausa() { timeout "$1" tail -f /dev/null; }

local_state() { # profilo
  "$PYTHON" -I -c "
import json,sys
u=json.load(open(sys.argv[1]+'/Local State',encoding='utf-8')).get('lithen',{}).get('update_check',{})
print('  Local State:', {k:u[k] for k in ('enabled','last_check','notified_version') if k in u} or 'nessuna voce')
" "$1"
}

scenario() { # nome porta_cdp url [json Local State iniziale]
  local nome=$1 porta=$2 url=$3 iniziale=${4:-}
  echo "=== $nome"
  local D="$T/$nome"
  mkdir -p "$D/home/.config" "$D/profilo"
  [[ -n "$iniziale" ]] && echo "$iniziale" > "$D/profilo/Local State"
  : > "$T/http.log"
  HOME="$D/home" XDG_CONFIG_HOME="$D/home/.config" \
    esegui_browser "$BIN" --user-data-dir="$D/profilo" --remote-debugging-port="$porta" --no-first-run \
    --enable-logging=stderr --lithen-update-url="$url" about:blank > "$D/log.txt" 2>&1 &
  local pid=$!
  # Il primo controllo parte un minuto dopo l'avvio.
  pausa 80
  echo "  richieste al server: $(grep -ac 'GET /' "$T/http.log")"
  grep -ao 'GET /[^ ]*' "$T/http.log" | sed 's/^/    /'
  grep -a 'Lithen update' "$D/log.txt" | sed 's/^.*\] /  log: /'
  chiudi_schede "$porta"
  wait "$pid"; echo "  uscita: $?"
  local_state "$D/profilo"
  grep -aE 'FATAL|Check failed' "$D/log.txt" | cut -c1-160 | head -3
}

# Manifesti di prova con la voce "windows", a partire da quello pubblicato:
# stessa versione di Brave, revisione rispetto a quella della build (LITHEN_REVISION).
prepara_windows() {
  # shellcheck source=/dev/null
  source "$S/../../config/version.env"
  rm -rf "$MANIFESTI"; mkdir -p "$MANIFESTI"
  curl -fsS "$SITO/update.json" -o "$MANIFESTI/pubblicato.json"
  "$PYTHON" -I - "$MANIFESTI" "$LITHEN_REVISION" <<'EOF'
import json, sys, time
cartella, rev = sys.argv[1], int(sys.argv[2])
base = json.load(open(f"{cartella}/pubblicato.json", encoding="utf-8"))
brave = base["linux"]["brave"]
ora = int(time.time())
def win(revisione, **altro):
    voce = {"brave": brave, "revision": revisione, "chromium": base["linux"].get("chromium", ""),
            "url": f"https://www.lithen.it/download/lithen-{brave}-{revisione}-setup.exe",
            "sha256": "0123456789abcdef" * 4, "size": 150000000}
    voce.update(altro)
    return voce
casi = {
    "nuovo": (win(rev + 1), ora + 7 * 86400),
    "uguale": (win(rev), ora + 7 * 86400),
    "inferiore": (win(rev - 1), ora + 7 * 86400),
    "scaduto": (win(rev + 1), ora - 3600),
    "url-esterno": (win(rev + 1, url="https://example.org/lithen-setup.exe"), ora + 7 * 86400),
    "senza-sha256": (win(rev + 1, sha256=None), ora + 7 * 86400),
}
for nome, (voce, scade) in casi.items():
    m = dict(base)
    m["issued"], m["expires"] = ora, scade
    m["windows"] = {k: v for k, v in voce.items() if v is not None}
    import os
    os.makedirs(f"{cartella}/{nome}", exist_ok=True)
    with open(f"{cartella}/{nome}/update.json", "w", encoding="utf-8", newline="\n") as f:
        json.dump(m, f, indent=2)
        f.write("\n")
print("revisione della build:", rev, "- manifesti in", cartella)
EOF
  rm -f "$MANIFESTI/pubblicato.json"
  ls "$MANIFESTI"
}

# Pulsante "Aggiorna" (Task 47): l'installer finto è una copia di hostname.exe di
# Windows (si chiude subito), servito da 127.0.0.1 (ammesso solo con
# --lithen-update-url). Un solo manifesto da firmare; il caso "alterato" serve lo
# stesso manifesto con un byte dell'installer cambiato.
INSTALLA=$P/task47-manifesto
prepara_installa() {
  # shellcheck source=/dev/null
  source "$S/../../config/version.env"
  rm -rf "$INSTALLA"; mkdir -p "$INSTALLA"
  cp /c/Windows/System32/HOSTNAME.EXE "$INSTALLA/lithen-test-setup.exe"
  curl -fsS "$SITO/update.json" -o "$INSTALLA/pubblicato.json"
  "$PYTHON" -I - "$INSTALLA" "$LITHEN_REVISION" "$PORTA_HTTP" <<'EOF'
import hashlib, json, os, sys, time
cartella, rev, porta = sys.argv[1], int(sys.argv[2]), sys.argv[3]
inst = open(f"{cartella}/lithen-test-setup.exe", "rb").read()
m = json.load(open(f"{cartella}/pubblicato.json", encoding="utf-8"))
ora = int(time.time())
m["issued"], m["expires"] = ora, ora + 7 * 86400
m["windows"] = {"brave": m["linux"]["brave"], "revision": rev + 1,
                "chromium": m["linux"].get("chromium", ""),
                "url": f"http://127.0.0.1:{porta}/installer/lithen-test-setup.exe",
                "sha256": hashlib.sha256(inst).hexdigest(), "size": len(inst)}
with open(f"{cartella}/update.json", "w", encoding="utf-8", newline="\n") as f:
    json.dump(m, f, indent=2)
    f.write("\n")
os.remove(f"{cartella}/pubblicato.json")
print("manifesto:", f"{cartella}/update.json")
EOF
}

# Clic sul pulsante della barra con UI Automation (nome "Aggiorna" o "Update").
premi_aggiorna() {
  powershell.exe -NoProfile -NonInteractive -Command '
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    $A = [System.Windows.Automation.AutomationElement]
    $tipo = New-Object System.Windows.Automation.PropertyCondition($A::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)
    $nomi = New-Object System.Windows.Automation.OrCondition(
      (New-Object System.Windows.Automation.PropertyCondition($A::NameProperty, "Aggiorna")),
      (New-Object System.Windows.Automation.PropertyCondition($A::NameProperty, "Update")))
    $c = New-Object System.Windows.Automation.AndCondition($tipo, $nomi)
    $b = $A::RootElement.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $c)
    if ($b) { $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); "  premuto: " + $b.Current.Name }
    else { "  pulsante non trovato" }' | tr -d '\r'
}

cartelle_update() { ls -d "$(cygpath "$LOCALAPPDATA")"/Temp/lithen-update* 2>/dev/null; }

installa() { # nome porta_cdp
  local nome=$1 porta=$2 D="$T/$1"
  echo "=== $nome"
  mkdir -p "$D/profilo"
  local prima; prima=$(cartelle_update | wc -l)
  esegui_browser "$BIN" --user-data-dir="$D/profilo" --remote-debugging-port="$porta" --no-first-run \
    --enable-logging=stderr --lithen-update-url="$U/installa/update.json" about:blank > "$D/log.txt" 2>&1 &
  local pid=$!
  pausa 80
  premi_aggiorna
  pausa 10
  grep -ao 'GET /[^ ]*' "$T/http.log" | sed 's/^/    /'
  grep -a 'Lithen update' "$D/log.txt" | sed 's/^.*\] /  log: /'
  echo "  cartelle lithen-update nuove: $(( $(cartelle_update | wc -l) - prima ))"
  cartelle_update | tail -n +$((prima + 1)) | while read -r c; do echo "    $(ls "$c")"; done
  chiudi_schede "$porta"
  wait "$pid"; echo "  uscita: $?"
  : > "$T/http.log"
}

case "${1:-}" in
  prepara-windows) prepara_windows; exit ;;
  prepara-installa) prepara_installa; exit ;;
esac

rm -rf "$T"; mkdir -p "$T"/srv/{uguale,alterato,nuovo}
curl -fsS "$SITO/update.json" -o "$T/srv/uguale/update.json"
curl -fsS "$SITO/update.json.sig" -o "$T/srv/uguale/update.json.sig"
cp "$T/srv/uguale/"* "$T/srv/nuovo/"
# Stessa firma, contenuto cambiato: revisione 99.
sed 's/"revision": [0-9]*/"revision": 99/' "$T/srv/uguale/update.json" > "$T/srv/alterato/update.json"
cp "$T/srv/uguale/update.json.sig" "$T/srv/alterato/"
echo "manifesto pubblicato: $(tr -d ' \n' < "$T/srv/uguale/update.json")"

if [[ "${1:-}" == firmati ]]; then
  for d in "$MANIFESTI"/*/; do
    n=$(basename "$d")
    [[ -f "$d/update.json.sig" ]] || { echo "manca la firma di $n: scripts/sign-release.sh --update $d/update.json" >&2; exit 1; }
    mkdir -p "$T/srv/win-$n"; cp "$d"/update.json* "$T/srv/win-$n/"
  done
fi

"$PYTHON" -I -m http.server "$PORTA_HTTP" --bind 127.0.0.1 --directory "$T/srv" 2> "$T/http.log" > /dev/null &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
pausa 1

U="http://127.0.0.1:$PORTA_HTTP"
if [[ "${1:-}" == installa ]]; then
  [[ -f "$INSTALLA/update.json.sig" ]] || { echo "manca la firma: scripts/sign-release.sh --update $INSTALLA/update.json" >&2; exit 1; }
  mkdir -p "$T/srv/installa" "$T/srv/installer"
  cp "$INSTALLA"/update.json* "$T/srv/installa/"
  cp "$INSTALLA/lithen-test-setup.exe" "$T/srv/installer/"
  installa buono 9396
  # Stessa dimensione, un byte diverso.
  "$PYTHON" -I -c "
import sys
p = sys.argv[1]; d = bytearray(open(p, 'rb').read()); d[-1] ^= 0xFF; open(p, 'wb').write(d)
" "$T/srv/installer/lithen-test-setup.exe"
  installa alterato 9397
  echo fine
  exit
fi
if [[ "${1:-}" == firmati ]]; then
  porta=9390
  for d in "$T"/srv/win-*/; do
    n=$(basename "$d")
    scenario "$n" $((porta++)) "$U/$n/update.json"
  done
  echo fine
  exit
fi
for s in "${@:-uguale alterato irraggiungibile spento}"; do
  for n in $s; do
    case $n in
      uguale) scenario uguale 9380 "$U/uguale/update.json" ;;
      alterato) scenario alterato 9381 "$U/alterato/update.json" ;;
      irraggiungibile) scenario irraggiungibile 9382 "http://127.0.0.1:1/update.json" ;;
      spento) scenario spento 9383 "$U/uguale/update.json" '{"lithen":{"update_check":{"enabled":false}}}' ;;
      nuovo) scenario nuovo 9384 "$U/nuovo/update.json" ;;
      *) echo "scenario sconosciuto: $n" >&2 ;;
    esac
  done
done
echo fine
