#!/usr/bin/env bash
# Task 15b: pagina, file atteso, passphrase prima dei dati. Solo dati finti.
set -u
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Cartella dei profili di prova: /tmp su Linux, work/prove (ignorata da git) su Windows.
# shellcheck source=../../scripts/host.sh
source "$S/../../scripts/host.sh"
P="${BRAVE_FORK_PROVE:-$PROVE_PREDEFINITA}"
mkdir -p "$P"
T=$P/task15b
BIN="${BIN:-$BIN_PREDEFINITO}"
EVAL="node $S/cdp-eval.mjs"
F=$T/cloud/profile.pb
PP='PassphraseFinta-15b-Robusta'
pausa() { timeout "$1" tail -f /dev/null; }
prefs() { mkdir -p "$T/$1/Default"; printf '{"sync":{"enable_local_sync_backend":%s,"local_sync_backend_dir":"%s"}}\n' "$2" "$(percorso_nativo "$F")" > "$T/$1/Default/Preferences"; }
avvia() {
  esegui_browser "$BIN" --user-data-dir="$T/$1" --remote-debugging-port="$2" --no-first-run --enable-logging=stderr >> "$T/$1.log" 2>&1 &
  eval "PID_$1=$!"; pausa 12
}
chiudi() {
  local porta=9391; [[ "$1" == B ]] && porta=9392
  curl -s --max-time 5 "http://127.0.0.1:$porta/json/list" | "$PYTHON" -I -c "
import json,sys,urllib.request
for p in json.load(sys.stdin):
    if p['type']=='page': urllib.request.urlopen('http://127.0.0.1:$porta/json/close/'+p['id']).read()
" 2>/dev/null
  local p; eval "p=\$PID_$1"; wait "$p"; echo "  chiusura $1: $?"
}
TESTO='(()=>{const o=[];const w=r=>{r.querySelectorAll("*").forEach(e=>{if(e.shadowRoot)w(e.shadowRoot);const t=[...e.childNodes].filter(n=>n.nodeType===3).map(n=>n.textContent.trim()).filter(Boolean).join(" ");if(t&&e.checkVisibility&&e.checkVisibility())o.push(t)})};w(document);return o.join(" | ").replace(/\s+/g," ").slice(0,700)})()'
pagina() { $EVAL "$1" chrome://settings/braveSync 4000 "$TESTO" | sed 's/^/  pagina: /'; }
# Scrive la passphrase nei campi della pagina (il secondo, se dato, al posto della
# ripetizione), preme Conferma, legge e chiude la finestra di conferma.
conferma() {
  local rip="${3:-$2}"
  $EVAL "$1" chrome://settings/braveSync/setup 4000 "new Promise(ok=>{const find=(r,sel)=>{let f=r.querySelector(sel);if(f)return f;for(const e of r.querySelectorAll('*'))if(e.shadowRoot&&(f=find(e.shadowRoot,sel)))return f;return null};const input=find(document,'#localSyncPassphrase');if(!input)return ok('campo assente');const page=find(document,'settings-brave-sync-subpage');page.localSyncPassphrase_='$2';page.localSyncPassphraseRepeat_='$rip';const b=[...page.shadowRoot.querySelectorAll('cr-button')].find(x=>/Conferma/.test(x.textContent));b.click();setTimeout(()=>{const d=page.shadowRoot.querySelector('#localSyncDialog');const t=d&&d.open?d.innerText.replace(/\\s+/g,' ').trim():'nessuna';if(d&&d.open)d.close();ok('premuto Conferma; errore: '+(page.localSyncPassphraseError_||'nessuno')+'; finestra: '+t)},3000)})"
}
segnalibro() { $EVAL "$1" chrome://bookmarks 2000 "chrome.bookmarks.create({parentId:'1',title:'$2',url:'https://example.org/$2'}).then(()=>'creato $2')"; }
elenco() { $EVAL "$1" chrome://bookmarks 2500 'chrome.bookmarks.search("Finto15b").then(r=>"segnalibri: "+JSON.stringify(r.map(b=>b.title)))'; }
problemi() { echo "  avvisi di $1: $(grep -a 'Sync a file: problema' "$T/$1.log" | sed -E 's/.*problema ([0-9]).*/\1/' | sort | uniq -c | tr -s ' ' | tr '\n' ';')"; }

rm -rf "$T"; mkdir -p "$T/cloud"

echo "=== 1. Profilo nuovo, Sync a file spenta"
prefs Z false; avvia Z 9393
$EVAL 9393 chrome://settings/braveSync 4000 "$TESTO" | sed 's/^/  pagina: /'
curl -s --max-time 5 http://127.0.0.1:9393/json/list | "$PYTHON" -I -c "
import json,sys,urllib.request
for p in json.load(sys.stdin):
    if p['type']=='page': urllib.request.urlopen('http://127.0.0.1:9393/json/close/'+p['id']).read()
" 2>/dev/null; wait "$PID_Z"

echo; echo "=== 2. Usa file esistente, ma il file non è ancora arrivato"
prefs B true; avvia B 9392
pausa 20
echo "  file creato: $([[ -e "$F" ]] && echo SÌ || echo no)"
problemi B
pagina 9392
chiudi B

echo; echo "=== 3. Crea nuovo file: niente dati prima della passphrase"
prefs A true; : > "$F.new"
avvia A 9391
pausa 8
echo "  file creato: $([[ -e "$F" ]] && echo sì || echo NO); segnale rimosso: $([[ -e "$F.new" ]] && echo NO || echo sì)"
pagina 9391
segnalibro 9391 Finto15bPrima
pausa 15
echo "  titolo nel file prima della passphrase: $(grep -aoc Finto15bPrima "$F")"
echo "  dimensione: $(stat -c %s "$F")"
conferma 9391 "$PP" "$PP-diversa"
conferma 9391 "$PP"
pausa 40
pagina 9391
echo "  titolo in chiaro nel file dopo: $(grep -aoc Finto15bPrima "$F"); passphrase in chiaro: $(grep -aoc "$PP" "$F")"
echo "  dimensione: $(stat -c %s "$F")"
$EVAL 9391 chrome://sync-internals 2500 'document.body.innerText.split("\n").filter(l=>/^(Passphrase Type|Bookmarks\t)/.test(l)).join("; ").replace(/\t/g,"=")'
chiudi A

echo; echo "=== 4. Secondo PC: il file arriva, poi la passphrase"
: > "$T/B.log"
avvia B 9392
pausa 30
pagina 9392
elenco 9392
conferma 9392 "sbagliata-ma-lunga-1234"
conferma 9392 "$PP"
pausa 40
elenco 9392
pagina 9392
problemi B
chiudi B
grep -aE 'FATAL|Check failed' "$T"/*.log | cut -c1-170 | head -4
echo "residui: $(processi_browser "$T")"
echo fine
