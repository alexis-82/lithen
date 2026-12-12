#!/usr/bin/env bash
# Passphrase personale su Sync a file. Un solo browser alla volta, solo dati finti.
set -u
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Cartella dei profili di prova: /tmp su Linux, work/prove (ignorata da git) su Windows.
# shellcheck source=../../scripts/host.sh
source "$S/../../scripts/host.sh"
P="${BRAVE_FORK_PROVE:-$PROVE_PREDEFINITA}"
mkdir -p "$P"
T=$P/task9-pp
BIN="${BIN:-$BIN_PREDEFINITO}"
EVAL="node $S/cdp-eval.mjs"
PW='PasswordFinta-Task9-7Q2x'
PP='PassphraseFinta-Task9-kV4m'
F=$T/condivisa/profile.pb

pausa() { timeout "$1" tail -f /dev/null; }
residui() { processi_browser "$T"; }
avvia() {
  [[ "$(residui)" == 0 ]] || { echo "ERRORE: browser ancora attivo"; exit 1; }
  [[ -f "$T/$1/Default/Preferences" ]] || \
    printf '{"sync":{"enable_local_sync_backend":true,"local_sync_backend_dir":"%s"}}\n' "$(percorso_nativo "$F")" > "$T/$1/Default/Preferences"
  esegui_browser "$BIN" --user-data-dir="$T/$1" --remote-debugging-port="$2" --no-first-run --skip-origin-startup-dialog > "$T/$1-$3.log" 2>&1 &
  PID=$!
  pausa 15
}
chiudi() {
  # Su Windows non c'è SIGTERM per un'app grafica: chiusura normale dalle schede.
  if ((HOST_WINDOWS)); then local porta=9341; [[ "$1" == B ]] && porta=9342; chiudi_schede "$porta"
  else pkill -TERM -f -- "^$BIN --user-data-dir=$T/$1 "; fi
  wait "$PID"; echo "chiusura: $?, residui: $(residui)"
}
stato() { $EVAL "$1" chrome://sync-internals 3000 'document.body.innerText.split("\n").filter(l=>/^(Transport State|User Actionable Error|Explicit Passphrase|Passphrase Required|Passphrase Type|Cryptographer Has Pending)/.test(l)).join("; ").replace(/\t/g,"=")'; }
leggi() {
  $EVAL "$1" chrome://bookmarks 3000 'chrome.bookmarks.search("FintoTask9").then(r=>"segnalibri: "+JSON.stringify(r.map(b=>b.title)))'
  $EVAL "$1" chrome://password-manager 4000 'new Promise(ok=>chrome.passwordsPrivate.getSavedPasswordList(l=>ok("password: "+JSON.stringify(l.map(p=>p.username)))))'
}
# Chiama un gestore delle impostazioni e restituisce la risposta.
gestore() { # porta metodo argomento
  $EVAL "$1" chrome://settings/braveSync 5000 "new Promise(ok=>{window.cr=window.cr||{};const o=cr.webUIResponse;const fine=setTimeout(()=>ok('nessuna risposta'),8000);cr.webUIResponse=(id,s,r)=>{if(id==='cbX'){clearTimeout(fine);ok('$2 -> '+JSON.stringify({s,r}))}else if(o)o(id,s,r)};chrome.send('SyncSetupGetSyncStatus',['cb0']);setTimeout(()=>chrome.send('$2',['cbX','$3']),1500)})"
}
cerca() {
  ls -l "$F" | cut -d' ' -f5
  for p in SegnalibroFintoTask9 example.org/task9 utente-finto "$PW" "$PP"; do
    printf '  %-30s %s righe\n' "$p" "$(grep -ac -- "$p" "$F")"
  done
}

echo "residui iniziali: $(residui)"
rm -rf "$T"; mkdir -p "$T/A/Default" "$T/B/Default" "$T/condivisa"
# Come "crea un nuovo file" nelle impostazioni: senza il segnaposto <file>.new il
# browser aspetta un file esistente invece di crearlo (patch brave/0012).
touch "$F.new"

echo "=== 1. A: dati, poi passphrase"
avvia A 9341 1
$EVAL 9341 chrome://bookmarks 3000 'chrome.bookmarks.create({parentId:"1",title:"SegnalibroFintoTask9",url:"https://example.org/task9"}).then(b=>"creato "+b.id)'
$EVAL 9341 chrome://password-manager 4000 "chrome.passwordsPrivate.addPassword({url:'https://example.org/',username:'utente-finto',password:'$PW',note:'',useAccountStore:false}).then(()=>'password aggiunta').catch(e=>'ERR '+e.message)"
pausa 12
gestore 9341 SyncSetupSetEncryptionPassphrase "$PP"
pausa 15
stato 9341
chiudi A
echo "--- file dopo A"; cerca

echo "=== 2. B: profilo vuoto, senza passphrase"
avvia B 9342 1
pausa 12
stato 9342
leggi 9342
echo "--- passphrase sbagliata"
gestore 9342 SyncSetupSetDecryptionPassphrase "sbagliata-123"
pausa 5
leggi 9342
echo "--- passphrase giusta"
gestore 9342 SyncSetupSetDecryptionPassphrase "$PP"
pausa 15
stato 9342
leggi 9342
$EVAL 9342 chrome://bookmarks 3000 'chrome.bookmarks.create({parentId:"1",title:"RitornoFintoTask9",url:"https://example.org/ritorno"}).then(b=>"creato "+b.id)'
pausa 15
chiudi B

echo "=== 3. A riaperto"
avvia A 9341 2
pausa 15
stato 9341
leggi 9341
chiudi A

echo "=== 4. B riaperto: la passphrase resta?"
avvia B 9342 2
pausa 8
stato 9342
leggi 9342
chiudi B
echo "--- file finale"; cerca
grep -aE 'FATAL|Check failed' "$T"/*.log | cut -c1-200
echo fine
