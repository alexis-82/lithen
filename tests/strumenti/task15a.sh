#!/usr/bin/env bash
# Conflitti del file di Sync. Solo dati finti.
set -u
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Cartella dei profili di prova, fuori dal progetto.
P="${BRAVE_FORK_PROVE:-/tmp/brave-fork-prove}"
mkdir -p "$P"
T=$P/task15a
BIN="${BIN:-$(cd "$S/../.." && pwd)/work/src/out/Static/brave}"
EVAL="node $S/cdp-eval.mjs"
F=$T/cloud/profile.pb
pausa() { timeout "$1" tail -f /dev/null; }
avvia() { # nome porta
  [[ -f "$T/$1/Default/Preferences" ]] || { mkdir -p "$T/$1/Default"; printf '{"sync":{"enable_local_sync_backend":true,"local_sync_backend_dir":"%s"}}\n' "$F" > "$T/$1/Default/Preferences"; }
  bwrap --die-with-parent --dev-bind / / --tmpfs /etc/brave -- "$BIN" --user-data-dir="$T/$1" --remote-debugging-port="$2" --no-first-run --enable-logging=stderr >> "$T/$1.log" 2>&1 &
  eval "PID_$1=$!"
  pausa 15
}
chiudi() { # nome: chiusura normale dalla finestra
  local porta=9381; [[ "$1" == B ]] && porta=9382
  curl -s --max-time 5 "http://127.0.0.1:$porta/json/list" | python3 -I -c "
import json,sys,urllib.request
for p in json.load(sys.stdin):
    if p['type']=='page': urllib.request.urlopen('http://127.0.0.1:$porta/json/close/'+p['id']).read()
"
  local p; eval "p=\$PID_$1"; wait "$p"; echo "chiusura $1: $?"
}
segnalibro() { $EVAL "$1" chrome://bookmarks 2000 "chrome.bookmarks.create({parentId:'1',title:'$2',url:'https://example.org/$2'}).then(()=>'creato $2')"; }
elenco() { $EVAL "$1" chrome://bookmarks 2500 'chrome.bookmarks.search("FintoT15").then(r=>"segnalibri: "+JSON.stringify(r.map(b=>b.title)))'; }
aggiorna() { $EVAL "$1" chrome://sync-internals 2500 '(()=>{const b=[...document.querySelectorAll("button,cr-button,input[type=button]")].find(e=>/Trigger GetUpdates/.test(e.innerText||e.value||""));if(!b)return "pulsante assente";b.click();return "GetUpdates richiesto"})()'; }
problemi() { echo "  avvisi di $1: $(grep -a 'Sync a file: problema' "$T/$1.log" | sed -E 's/.*problema ([0-9]).*/\1/' | sort | uniq -c | tr -s ' ' | tr '\n' ';')"; }
impronta() { sha256sum "$F" | cut -c1-16; }

rm -rf "$T"; mkdir -p "$T/cloud"; mkdir -p "$T/log"

echo "=== 0. Base: A crea un segnalibro"
avvia A 9381
segnalibro 9381 FintoT15base
pausa 15
ls "$T/cloud" | tr '\n' ' '; echo
chiudi A
pausa 2
echo "file di blocco dopo la chiusura: $(ls "$T/cloud" | grep -c '\.lock$')"
cp "$F" "$T/stato-base.pb"

echo; echo "=== 1. File in uso: A aperto, poi B sullo stesso file"
avvia A 9381
segnalibro 9381 FintoT15primoA
pausa 14
I=$(impronta)
avvia B 9382
segnalibro 9382 FintoT15daB
pausa 20
echo "  file invariato da B: $([[ "$I" == "$(impronta)" ]] && echo sì || echo NO)"
problemi B
elenco 9382
chiudi B
chiudi A
pausa 2

caso_conflitto() { # titolo azione
  echo; echo "=== $1"
  : > "$T/A.log"
  rm -f "$T"/cloud/*conflict-*
  avvia A 9381
  eval "$2"
  I=$(impronta)
  [[ -n "${EV:-}" ]] && { wait "$EV"; unset EV; }
  pausa 8
  echo "  file non sovrascritto: $([[ "$I" == "$(impronta)" ]] && echo sì || echo NO)"
  problemi A
  ls "$T/cloud" | grep -c 'conflict-' | sed 's/^/  copie di salvataggio: /'
  C=$(ls "$T/cloud" | grep 'conflict-' | head -1)
  [[ -n "$C" ]] && echo "  voci nella copia: $(grep -aoc "$3" "$T/cloud/$C")"
  segnalibro 9381 FintoT15DopoConflitto
  pausa 6
  echo "  ancora non sovrascritto: $([[ "$I" == "$(impronta)" ]] && echo sì || echo NO)"
  chiudi A
  pausa 2
  echo "  dopo la chiusura, non sovrascritto: $([[ "$I" == "$(impronta)" ]] && echo sì || echo NO)"
  echo "  riavvio di A:"
  : > "$T/A.log"
  avvia A 9381
  pausa 6
  $EVAL 9381 chrome://bookmarks 2500 'chrome.bookmarks.search("FintoT15").then(r=>"segnalibri nel profilo: "+r.length)'
  segnalibro 9381 FintoT15Riavvio
  pausa 6
  pausa 12
  echo "  scrive di nuovo sul file: $([[ "$I" != "$(impronta)" ]] && echo sì || echo NO)"
  echo "  voci riportate nel file: $(grep -aoc "$3" "$F")"
  echo "  ripartenza: $(grep -ac 'client più avanti' "$T/A.log")"
  $EVAL 9381 chrome://sync-internals 2500 'document.body.innerText.split("\\n").filter(l=>/^(Transport State|User Actionable Error|Disable Reasons)/.test(l)).join("; ").replace(/\\t/g,"=")'
  problemi A
  chiudi A
  pausa 2
}
cp "$F" "$T/ultimo-buono.pb"
caso_conflitto "2a. Modifiche in corso mentre arriva un altro file" '
$EVAL 9381 chrome://bookmarks 1500 "new Promise(ok=>{let n=0;const t=setInterval(()=>{chrome.bookmarks.create({parentId:\"1\",title:\"FintoT15Corsa\"+(++n),url:\"https://example.org/c\"+n});if(n>=70){clearInterval(t);ok(\"creati \"+n)}},120)})" &
EV=$!
pausa 6
cp "$T/stato-base.pb" "$F"' FintoT15Corsa
cp "$T/ultimo-buono.pb" "$F"
caso_conflitto "2b. Nessuna modifica in corso, ma arriva un file più vecchio" '
pausa 3
cp "$T/stato-base.pb" "$F"
pausa 1
aggiorna 9381' FintoT15primoA

echo; echo "=== 3. Copia in conflitto del client cloud"
: > "$T/A.log"
cp "$T/stato-base.pb" "$T/cloud/profile (conflicted copy 2026-11-05 120000).pb"
I=$(sha256sum "$T/cloud/profile (conflicted copy 2026-11-05 120000).pb" | cut -c1-16)
avvia A 9381
segnalibro 9381 FintoT15Copia
pausa 15
problemi A
echo "  copia intatta: $([[ "$I" == "$(sha256sum "$T/cloud/profile (conflicted copy 2026-11-05 120000).pb" | cut -c1-16)" ]] && echo sì || echo NO)"
chiudi A
pausa 2
rm -f "$T/cloud/profile (conflicted copy 2026-11-05 120000).pb"

echo; echo "=== 4. Modificato altrove senza modifiche locali: si ricarica"
: > "$T/A.log"; : > "$T/B.log"
cp "$F" "$T/f1.pb"
avvia B 9382
pausa 5
segnalibro 9382 FintoT15AltroPC
pausa 5
chiudi B
pausa 2
cp "$F" "$T/f2.pb"
cp "$T/f1.pb" "$F"
avvia A 9381
pausa 8
elenco 9381 | grep -c AltroPC | sed 's/^/  AltroPC prima: /'
cp "$T/f2.pb" "$F"
aggiorna 9381
pausa 10
elenco 9381 | grep -c AltroPC | sed 's/^/  AltroPC dopo: /'
problemi A
chiudi A

echo; echo "=== 5. Spegnimento brusco: il blocco di un processo morto non ferma il riavvio"
: > "$T/A.log"
avvia A 9381
pausa 3
pkill -KILL -f -- "^$BIN --user-data-dir=$T/A "
pausa 3
echo "  blocco rimasto: $(ls "$T/cloud" | grep -c '\.lock$')"
avvia A 9381
segnalibro 9381 FintoT15DopoCrash
pausa 5
echo "  segnalibro nel file: $(grep -aoc FintoT15DopoCrash "$F")"
problemi A
chiudi A
grep -aE 'FATAL|Check failed' "$T"/*.log | cut -c1-170 | head -4
echo "residui: $(pgrep -fc -- "user-data-dir=$T/" || true)"
echo fine
