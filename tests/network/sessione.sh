#!/usr/bin/env bash
# Sessione di prova della rete: profilo nuovo, avvio, navigazione, inattività,
# chiusura pulita; poi analisi del NetLog con la lista ammessa.
#   tests/network/sessione.sh [URL_IN_PIÙ...]
# Gli URL in più si aggiungono a pagine.txt (servono a provare che un host
# fuori lista fa fallire l'analisi).
# Variabili: BRAVE_FORK_PROVE (cartella dei profili, predefinita /tmp/brave-fork-prove),
#   AVVIO_S (attesa dopo l'avvio, 30), INATTIVO_S (inattività finale, 120),
#   BIN (binario, predefinito out/Static/brave).
# Il NetLog resta fuori dal repository: può contenere chiavi negli URL.
set -u
QUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$QUI/../.." && pwd)"
STRUMENTI="$ROOT/tests/strumenti"
BIN="${BIN:-$ROOT/work/src/out/Static/brave}"
P="${BRAVE_FORK_PROVE:-/tmp/brave-fork-prove}/rete"
AVVIO_S="${AVVIO_S:-30}"
INATTIVO_S="${INATTIVO_S:-120}"
PORTA=9380
PORTA_LOCALE=9381

pausa() { timeout "$1" tail -f /dev/null; }

[[ -x "$BIN" ]] || { echo "binario non trovato: $BIN" >&2; exit 2; }
if pgrep -f -- "--user-data-dir=$P/profilo" > /dev/null; then
  echo "una sessione precedente è ancora attiva" >&2; exit 2
fi

rm -rf "${P:?}"
mkdir -p "$P/home/.config" "$P/www"
echo '<!doctype html><title>Prova</title><p>Pagina locale della sessione di rete.</p>' > "$P/www/pagina.html"
python3 -I -m http.server "$PORTA_LOCALE" --bind 127.0.0.1 --directory "$P/www" > "$P/server.txt" 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null' EXIT

echo "avvio: profilo nuovo in $P/profilo"
HOME="$P/home" XDG_CONFIG_HOME="$P/home/.config" \
  bwrap --die-with-parent --dev-bind / / --tmpfs /etc/brave -- \
  "$BIN" --user-data-dir="$P/profilo" --remote-debugging-port="$PORTA" \
  --log-net-log="$P/netlog.json" --net-log-capture-mode=Default \
  --enable-logging=stderr > "$P/log.txt" 2>&1 &
BROWSER=$!
pausa "$AVVIO_S"
curl -s --max-time 5 "http://127.0.0.1:$PORTA/json/version" > /dev/null \
  || { echo "il browser non risponde su DevTools; vedi $P/log.txt" >&2; kill "$BROWSER"; exit 2; }

mapfile -t PAGINE < <(grep -vE '^\s*(#|$)' "$QUI/pagine.txt")
for url in "${PAGINE[@]}" "$@"; do
  url="${url//\{LOCALE\}/http://127.0.0.1:$PORTA_LOCALE}"
  printf 'navigazione: %s -> ' "$url"
  node "$STRUMENTI/cdp-eval.mjs" "$PORTA" "$url" 6000 'document.title || location.href'
done

echo "inattività: $INATTIVO_S s"
pausa "$INATTIVO_S"

echo "chiusura delle schede via DevTools"
curl -s --max-time 5 "http://127.0.0.1:$PORTA/json/list" | python3 -I -c "
import json,sys,urllib.request
for p in json.load(sys.stdin):
    if p['type']=='page':
        urllib.request.urlopen(f'http://127.0.0.1:$PORTA/json/close/{p[\"id\"]}').read()
"
for _ in $(seq 30); do kill -0 "$BROWSER" 2>/dev/null || break; pausa 1; done
if kill -0 "$BROWSER" 2>/dev/null; then
  echo "il browser non si è chiuso: SIGTERM (NetLog forse troncato)"
  kill -TERM "$BROWSER"
fi
wait "$BROWSER"; USCITA=$?
echo "uscita del browser: $USCITA"
grep -aE 'FATAL|Check failed' "$P/log.txt" | cut -c1-160 | head -4

echo
python3 -I "$QUI/analizza.py" "$P/netlog.json" "$QUI/ammessi.txt" "$QUI/pagine.txt"
ESITO=$?
echo "NetLog: $P/netlog.json"
[[ "$USCITA" == 0 ]] || ESITO=2
exit "$ESITO"
