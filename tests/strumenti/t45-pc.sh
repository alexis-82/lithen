#!/usr/bin/env bash
# Task 45, prova di Sync tra due PC (Linux e Windows) con un file di prova in una
# cartella sincronizzata dal client cloud (Nextcloud). Solo dati finti: profilo di
# prova a parte, passphrase finta, segnalibri FintoT45*; mai il file vero profile.pb.
#   t45-pc.sh avvia        apre il profilo di prova (resta aperto, porta 9401)
#   t45-pc.sh crea         solo sul primo PC: passphrase finta e un segnalibro
#   t45-pc.sh unisci       sul secondo PC: stessa passphrase finta, si unisce alla catena
#   t45-pc.sh segna TITOLO aggiunge il segnalibro FintoT45<TITOLO>
#   t45-pc.sh elenco       segnalibri FintoT45 del profilo
#   t45-pc.sh stato        stato di Sync e ultimi problemi del Sync a file
#   t45-pc.sh copie        file di prova, copie in conflitto e copie unite (.unita)
#   t45-pc.sh chiudi       chiude il browser come dalla finestra
# Variabili: T45_FILE (file di prova; predefinito ~/Nextcloud/Lithen/prova-t45.pb),
# T45_PROFILO (profilo di prova; predefinito t45-Lnx o t45-Win nella cartella delle
# prove), BIN (browser; predefinito la build Static, vedi scripts/host.sh).
set -u
R="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
S="$R/tests/strumenti"
# shellcheck source=../../scripts/host.sh
source "$R/scripts/host.sh"
BIN="${BIN:-$BIN_PREDEFINITO}"
F="${T45_FILE:-$HOME/Nextcloud/Lithen/prova-t45.pb}"
if ((HOST_WINDOWS)); then PC=Win; else PC=Lnx; fi
T="${T45_PROFILO:-$PROVE_PREDEFINITA/t45-$PC}"
EVAL="node $S/cdp-eval.mjs"
PORTA=9401
PP="PassphraseFinta-T45-Nc7w"

passphrase() {
  $EVAL $PORTA chrome://settings/braveSync 5000 "new Promise(ok=>{window.cr=window.cr||{};const o=cr.webUIResponse;const fine=setTimeout(()=>ok('nessuna risposta'),8000);cr.webUIResponse=(id,s,r)=>{if(id==='cbX'){clearTimeout(fine);ok('passphrase -> '+JSON.stringify({s,r}))}else if(o)o(id,s,r)};chrome.send('SyncSetupGetSyncStatus',['cb0']);setTimeout(()=>chrome.send('$1',['cbX','$PP']),1500)})"
}

case "${1:-}" in
  avvia)
    [[ "$(basename "$F")" == profile.pb ]] && { echo "T45_FILE non può essere il file vero profile.pb" >&2; exit 1; }
    if [[ ! -f "$T/Default/Preferences" ]]; then
      mkdir -p "$T/Default"
      printf '{"sync":{"enable_local_sync_backend":true,"local_sync_backend_dir":"%s"}}\n' "$(percorso_nativo "$F")" > "$T/Default/Preferences"
    fi
    ( esegui_browser "$BIN" --user-data-dir="$T" --remote-debugging-port=$PORTA --no-first-run --enable-logging=stderr >> "$T.log" 2>&1 & )
    timeout 15 tail -f /dev/null; echo "avviato: profilo $T, file $F" ;;
  crea)
    passphrase SyncSetupSetEncryptionPassphrase
    timeout 10 tail -f /dev/null
    "$0" segna "$PC" ;;
  unisci)
    passphrase SyncSetupSetDecryptionPassphrase ;;
  segna)
    $EVAL $PORTA chrome://bookmarks 2000 "chrome.bookmarks.create({parentId:'1',title:'FintoT45$2',url:'https://example.org/$2'}).then(()=>'creato FintoT45$2')" ;;
  elenco)
    $EVAL $PORTA chrome://bookmarks 2500 'chrome.bookmarks.search("FintoT45").then(r=>"segnalibri: "+JSON.stringify(r.map(b=>b.title).sort()))' ;;
  stato)
    $EVAL $PORTA chrome://sync-internals 2500 'document.body.innerText.split("\n").filter(l=>/^(Transport State|User Actionable Error|Passphrase Required|Last Synced)/.test(l)).join("; ").replace(/\t/g,"=")'
    grep -a 'Sync a file' "$T.log" | tail -5 | cut -c1-200 ;;
  copie)
    d="$(dirname "$F")"; b="$(basename "$F" .pb)"
    ls -la "$d" | grep -F "$b" ;;
  chiudi)
    chiudi_schede $PORTA; echo "residui: $(processi_browser "$T")" ;;
  *)
    sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
