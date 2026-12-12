#!/usr/bin/env bash
# Esegue le prove di Shields su un browser, con profilo nuovo e policy di sistema nascosta.
#   tests/confronto/esegui.sh NOME BINARIO
# Esempi:
#   tests/confronto/esegui.sh fork work/src/out/Static/brave
#   tests/confronto/esegui.sh brave /opt/brave-origin-bin/brave
# Scrive $BRAVE_FORK_PROVE/confronto/NOME.json. Variabile: AVVIO_S (attesa per le liste, 240;
# con la patch brave/0017 al fork bastano circa 2 minuti).
# Su Windows (Git Bash): tests/confronto/esegui.sh fork work/src/out/Static/lithen.exe,
# senza bwrap (le policy di sistema stanno nel registro) e con i risultati in work/prove.
set -u
QUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$QUI/../.." && pwd)"
# shellcheck source=../../scripts/host.sh
source "$ROOT/scripts/host.sh"
STRUMENTI="$QUI/../strumenti"
NOME="${1:?nome}"
BIN="${2:?binario}"
if ((HOST_WINDOWS)); then PROVE="${BRAVE_FORK_PROVE:-$ROOT/work/prove}"
else PROVE="${BRAVE_FORK_PROVE:-/tmp/brave-fork-prove}"; fi
P="$PROVE/confronto/$NOME"
OUT="$PROVE/confronto/$NOME.json"
nativo() { if ((HOST_WINDOWS)); then cygpath -w "$1"; else printf '%s' "$1"; fi; }
AVVIO_S="${AVVIO_S:-240}"
# Siti veri con molta pubblicità: si contano le richieste bloccate.
SITI=(https://www.repubblica.it/ https://www.corriere.it/ https://www.ilmeteo.it/)
PORTA=9400
PORTA_LOCALE=9401

pausa() { timeout "$1" tail -f /dev/null; }
valuta() { node "$STRUMENTI/cdp-eval.mjs" "$PORTA" "$1" "$2" "$3"; }

[[ -x "$BIN" ]] || { echo "binario non trovato: $BIN" >&2; exit 2; }
rm -rf "${P:?}"
mkdir -p "$P/home/.config"
"$PYTHON" -I -m http.server "$PORTA_LOCALE" --bind 127.0.0.1 --directory "$QUI" > /dev/null 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null' EXIT

OPZIONI=(--user-data-dir="$(nativo "$P/profilo")" --remote-debugging-port="$PORTA" --no-first-run)
if ((HOST_WINDOWS)); then
  MSYS_NO_PATHCONV=1 "$BIN" "${OPZIONI[@]}" > "$P/log.txt" 2>&1 &
else
  HOME="$P/home" XDG_CONFIG_HOME="$P/home/.config" \
    bwrap --die-with-parent --dev-bind / / --tmpfs /etc/brave -- \
    "$BIN" "${OPZIONI[@]}" > "$P/log.txt" 2>&1 &
fi
BROWSER=$!
echo "$NOME: attesa di $AVVIO_S s per le liste"
pausa "$AVVIO_S"

ATTESA='new Promise(ok=>{const f=()=>window.finito?ok(JSON.stringify(window.risultati)):setTimeout(f,200);f();})'
# Due siti diversi (127.0.0.1 e localhost) per vedere se l'impronta cambia tra siti.
SITO_A=$(valuta "http://127.0.0.1:$PORTA_LOCALE/prove.html" 2000 "$ATTESA")
SITO_B=$(valuta "http://localhost:$PORTA_LOCALE/prove.html" 2000 "$ATTESA")
# deviceMemory e hardwareConcurrency hanno pochi valori possibili: due siti
# possono coincidere per caso, quindi si campionano su 6 siti (un server per indirizzo).
CAMPIONI=()
for i in 1 2 3 4 5 6; do
  "$PYTHON" -I -m http.server $((PORTA_LOCALE + 1)) --bind "127.0.0.$i" --directory "$QUI" > /dev/null 2>&1 &
  SRV_I=$!
  # Su Windows Python impiega più di 1 s ad aprire il server: si aspetta che risponda,
  # altrimenti il browser carica una pagina d'errore (contesto non sicuro, niente deviceMemory).
  for _ in $(seq 20); do curl -s -o /dev/null --max-time 1 "http://127.0.0.$i:$((PORTA_LOCALE + 1))/prove.html" && break; pausa 0.5; done
  CAMPIONI+=("$(valuta "http://127.0.0.$i:$((PORTA_LOCALE + 1))/prove.html" 2000 \
    'JSON.stringify([navigator.deviceMemory, navigator.hardwareConcurrency])')")
  kill "$SRV_I"
done
BLOCCHI="$P/blocchi.jsonl"
for url in "${SITI[@]}"; do
  printf '{"url": "%s", "esito": %s}\n' "$url" \
    "$(node "$QUI/blocchi.mjs" "$PORTA" "$url" 15000 || echo null)" >> "$BLOCCHI"
done

curl -s --max-time 5 "http://127.0.0.1:$PORTA/json/list" | "$PYTHON" -I -c "
import json,sys,urllib.request
for p in json.load(sys.stdin):
    if p['type']=='page':
        try:
            urllib.request.urlopen(f'http://127.0.0.1:$PORTA/json/close/{p[\"id\"]}').read()
        except OSError:
            pass  # scheda già chiusa
"
for _ in $(seq 30); do kill -0 "$BROWSER" 2>/dev/null || break; pausa 1; done
kill -0 "$BROWSER" 2>/dev/null && kill -TERM "$BROWSER"
wait "$BROWSER"; USCITA=$?

"$PYTHON" -I - "$OUT" "$NOME" "$USCITA" "$BLOCCHI" "$SITO_A" "$SITO_B" "${CAMPIONI[@]}" <<'EOF'
import json, sys
out, nome, uscita, blocchi, a, b, *campioni = sys.argv[1:]
def carica(t):
    try:
        return json.loads(t)
    except json.JSONDecodeError:
        return {"errore": t[:300]}
siti = [json.loads(r) for r in open(blocchi, encoding="utf-8") if r.strip()]
json.dump({"nome": nome, "uscita": int(uscita), "siti": siti,
           "campioni_6_siti": [carica(c) for c in campioni],
           "sito_a": carica(a), "sito_b": carica(b)},
          open(out, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
print("scritto", out)
EOF
echo "uscita del browser: $USCITA"
