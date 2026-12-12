#!/usr/bin/env bash
# Pulsante "Sincronizza ora" della pagina Sync (patch brave/0012). Solo dati finti.
#   bash tests/strumenti/sync-ora.sh
# B resta aperto mentre A aggiunge un segnalibro; senza il pulsante B lo vedrebbe
# solo al controllo periodico (8 ore) o al riavvio. Il blocco del file di B viene
# fatto scadere a mano, come dopo 15 minuti di inattività.
set -u
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../scripts/host.sh
source "$S/../../scripts/host.sh"
P="${BRAVE_FORK_PROVE:-$PROVE_PREDEFINITA}"
T=$P/sync-ora
BIN="${BIN:-$BIN_PREDEFINITO}"
EVAL="node $S/cdp-eval.mjs"
F=$T/cloud/profile.pb
PP='PassphraseFinta-Ora-Robusta'
pausa() { timeout "$1" tail -f /dev/null; }
prefs() { mkdir -p "$T/$1/Default"; printf '{"sync":{"enable_local_sync_backend":true,"local_sync_backend_dir":"%s"}}\n' "$(percorso_nativo "$F")" > "$T/$1/Default/Preferences"; }
avvia() {
  esegui_browser "$BIN" --user-data-dir="$T/$1" --remote-debugging-port="$2" --no-first-run >> "$T/$1.log" 2>&1 &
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
TROVA="const find=(r,sel)=>{let f=r.querySelector(sel);if(f)return f;for(const e of r.querySelectorAll('*'))if(e.shadowRoot&&(f=find(e.shadowRoot,sel)))return f;return null};const page=find(document,'settings-brave-sync-subpage');"
passphrase() {
  $EVAL "$1" chrome://settings/braveSync/setup 4000 "new Promise(ok=>{${TROVA}page.localSyncPassphrase_='$PP';page.localSyncPassphraseRepeat_='$PP';[...page.shadowRoot.querySelectorAll('cr-button')].find(x=>/Conferma/.test(x.textContent)).click();setTimeout(()=>{const d=page.shadowRoot.querySelector('#localSyncDialog');if(d&&d.open)d.close();ok('passphrase: '+(page.localSyncPassphraseError_||'ok'))},3000)})"
}
segnalibro() { $EVAL "$1" chrome://bookmarks 2000 "chrome.bookmarks.create({parentId:'1',title:'$2',url:'https://example.org/$2'}).then(()=>'creato $2')"; }
elenco() { $EVAL "$1" chrome://bookmarks 2500 'chrome.bookmarks.search("FintoOra").then(r=>"segnalibri: "+JSON.stringify(r.map(b=>b.title).sort()))'; }
ultima() { $EVAL "$1" chrome://settings/braveSync/setup 4000 "(()=>{${TROVA}const b=[...page.shadowRoot.querySelectorAll('cr-button')].find(x=>/Sincronizza ora/.test(x.textContent));return page.localSyncLastText_(page.localSync_)+' | pulsante visibile: '+!!(b&&!b.closest('.cr-row').hidden)})()"; }
sincronizza() {
  $EVAL "$1" chrome://settings/braveSync/setup 4000 "new Promise(ok=>{${TROVA}const b=[...page.shadowRoot.querySelectorAll('cr-button')].find(x=>/Sincronizza ora/.test(x.textContent));if(!b)return ok('pulsante assente');b.click();const t0=Date.now();const i=setInterval(()=>{if(!page.localSyncNowBusy_){clearInterval(i);ok('esito dopo '+Math.round((Date.now()-t0)/1000)+' s: '+page.localSyncNowMessage_)}},500)})"
}

rm -rf "${T:?}"; mkdir -p "$T/cloud"

echo "=== 1. A crea il file, imposta la passphrase, aggiunge FintoOra1"
prefs A; : > "$F.new"; avvia A 9391
passphrase 9391
segnalibro 9391 FintoOra1
# la passphrase arriva nel file dopo circa 30 s (attesa del client dopo i rifiuti)
pausa 60
chiudi A

echo "=== 2. B usa il file e resta aperto"
prefs B; avvia B 9392
pausa 20
passphrase 9392
pausa 40
elenco 9392
ultima 9392

echo "=== 3. Il blocco di B scade (come dopo 15 minuti di inattività)"
"$PYTHON" -I - "$F.lock" <<'EOF'
import sys, time
p = sys.argv[1]
r = open(p).read().split('\n')
r[1] = str(int(time.time() * 1000) - 20 * 60 * 1000)
open(p, 'w').write('\n'.join(r))
print('  blocco retrodatato di 20 minuti')
EOF

echo "=== 4. A si riapre, aggiunge FintoOra2 e si chiude"
avvia A 9391
pausa 15
segnalibro 9391 FintoOra2
pausa 30
chiudi A

echo "=== 5. B prima e dopo Sincronizza ora"
elenco 9392
sincronizza 9392
elenco 9392
ultima 9392
chiudi B
grep -aE 'FATAL|Check failed' "$T"/*.log | cut -c1-170 | head -4
echo "residui: $(processi_browser "$T")"
echo fine
