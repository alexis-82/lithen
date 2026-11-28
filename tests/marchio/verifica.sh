#!/usr/bin/env bash
# Verifica del marchio (Task 20-23) su un binario compilato.
#   tests/marchio/verifica.sh [BINARIO]
# 1. stringhe con "Brave" rimaste nei pacchetti delle lingue (conta-brave.py);
# 2. cartella del profilo predefinita, con HOME temporanea: deve essere quella di
#    branding.env e non BraveSoftware/... (avvio senza DevTools, che Chromium
#    non permette sulla cartella predefinita);
# 3. catture della pagina "Informazioni" e di chrome://version, in
#    $BRAVE_FORK_PROVE/marchio/, da guardare a occhio.
set -u
QUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$QUI/../.." && pwd)"
BIN="${1:-$ROOT/work/src/out/Static/brave}"
P="${BRAVE_FORK_PROVE:-/tmp/brave-fork-prove}/marchio"
PORTA=9450
# branding.env ha valori con spazi: si legge solo la riga che serve.
CARTELLA_PROFILO="$(sed -n 's/^CARTELLA_PROFILO=//p' "$ROOT/branding/branding.env")"
pausa() { timeout "$1" tail -f /dev/null; }
ESITO=0

echo "== 1. stringhe"
python3 -I "$QUI/conta-brave.py" || ESITO=1

echo "== 2. cartella del profilo predefinita"
rm -rf "${P:?}"
mkdir -p "$P/home/.config"
HOME="$P/home" XDG_CONFIG_HOME="$P/home/.config" \
  bwrap --die-with-parent --dev-bind / / --tmpfs /etc/brave -- "$BIN" --no-first-run \
  > "$P/log-predefinito.txt" 2>&1 &
B=$!
pausa 15
kill -TERM "$B"; wait "$B" 2>/dev/null
ls "$P/home/.config"
# Le build non Release aggiungono il canale (es. -Development).
trovata="$(find "$P/home/.config" -maxdepth 1 -name "$CARTELLA_PROFILO*" -type d | head -1)"
if [[ -n "$trovata" && ! -e "$P/home/.config/BraveSoftware" ]]; then
  echo "ok: profilo in ~/.config/${trovata##*/}"
else
  echo "ERRORE: profilo non in ~/.config/$CARTELLA_PROFILO"; ESITO=1
fi

echo "== 3. pagina Informazioni e chrome://version"
HOME="$P/home" XDG_CONFIG_HOME="$P/home/.config" \
  bwrap --die-with-parent --dev-bind / / --tmpfs /etc/brave -- "$BIN" --no-first-run \
  --user-data-dir="$P/profilo" --remote-debugging-port="$PORTA" > "$P/log.txt" 2>&1 &
B=$!
pausa 12
for pagina in chrome://settings/help chrome://version chrome://settings chrome://welcome chrome://newtab; do
  nome="$(echo "$pagina" | tr -c 'a-z' '_')"
  node "$QUI/cattura.mjs" "$PORTA" "$pagina" 4000 "$P/$nome.png"
done
node "$ROOT/tests/strumenti/cdp-eval.mjs" "$PORTA" chrome://version 2000 \
  'document.body.innerText.split("\n").slice(0,4).join(" | ")'
curl -s --max-time 5 "http://127.0.0.1:$PORTA/json/list" | python3 -I -c "
import json,sys,urllib.request
for p in json.load(sys.stdin):
    if p['type']=='page':
        try: urllib.request.urlopen('http://127.0.0.1:$PORTA/json/close/'+p['id']).read()
        except OSError: pass"
for _ in $(seq 20); do kill -0 "$B" 2>/dev/null || break; pausa 1; done
kill -0 "$B" 2>/dev/null && kill -TERM "$B"
wait "$B"; echo "uscita del browser: $?"
grep -aE 'FATAL|Check failed' "$P"/log*.txt | cut -c1-160 | head -4
exit "$ESITO"
