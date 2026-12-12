# Checklist dell'interfaccia: componenti rimossi

Build `Static` senza patch, v1.98.63, eseguita il 2026-11-05 su profilo nuovo.

La policy di sistema di questo PC è nascosta al browser di test, altrimenti coprirebbe i residui:

```
bwrap --die-with-parent --dev-bind / / --tmpfs /etc/brave -- work/src/out/Static/brave \
  --user-data-dir=PROFILO_TEMPORANEO --remote-debugging-port=9350 --no-first-run --skip-origin-startup-dialog
node tests/ui-scan.mjs 9350
```

Lo script legge il testo visibile delle pagine web interne. Non vede menu e barre native del browser, che vanno controllati a mano.

## Pagine interne e impostazioni

Esito: **ok** = nessun residuo, **residuo** = da trattare, **a mano** = da verificare a occhio.

| Componente | Pagine interne | Impostazioni | Esito |
|---|---|---|---|
| Rewards / Ads | `rewards`, `rewards-internals` assenti | Rotta assente | ok |
| Leo AI | `leo-ai`, `ai-chat`, `chat` assenti | Rotte assenti | ok |
| Wallet | `wallet`, `ledger`, `trezor` assenti | `wallet` assente; `web3` si apre ma resta vuota | ok, da ricontrollare `web3` |
| VPN | `vpn`, `brave-vpn`, `vpn-panel` assenti | Rotte assenti | ok |
| News | `news`, `news-internals` assenti | Rotta assente | ok |
| Talk | `talk` assente | Rotta assente | ok |
| Playlist | `playlist`, `playlist-panel` assenti | Rotta assente | ok |
| Tor | `tor-internals`, `onion` assenti | Rotta assente | ok |
| Telemetria (P3A, statistiche) | Nessuna pagina propria | Nessuna voce in Privacy | ok |
| Nuova scheda | Nessun widget di News, Rewards o Talk | | ok |

## Residui trovati

| Residuo | Dove | Esito |
|---|---|---|
| Dialog di acquisto di Origin | `chrome://brave-origin-startup/` | Rimosso su Linux: Task 12 e patch 0009 |
| Pagina con "Fetch VPN state" e "Fetch Leo state" | `chrome://skus-internals/` | Rimossa: patch 0009 |
| "Invia automaticamente i rapporti di diagnostica" | Impostazioni, Privacy | Sezione rimossa; nessun invio a `cr.brave.com`: patch 0009 |
| Modulo che invia dati a Brave | `chrome://feedback/` | Rimosso: patch 0010 |
| Pagina dell'aggiornamento | `chrome://updater/` | Rimossa: patch 0010 |
| "Continua a eseguire applicazioni in background" | Impostazioni, Sistema | Resta, spenta di default: Task 14 |
| Proposta di catena di Brave | Impostazioni, Sync | Aperto: Task 15b |
| "Benvenuto su Brave" e altri nomi | `chrome://welcome/`, varie | Superato con il nome definitivo Lithen (2026-11-08, `tests/marchio/`): nome e logo in benvenuto, impostazioni, "Informazioni", `chrome://version`; 0 stringhe con "Brave" non ammesse in inglese e italiano. Schema delle pagine interne `lithen://`, con `brave://` come alias (patch `brave/0019`) |

Pagine di Chromium aperte ma estranee a `componenti.txt`, quindi lasciate così per i Non-Goals: `notebooks-internals`, `on-device-internals`. Le voci `glic`, `glic-experimental-opt-in`, `private-ai-internals`, `skills` e `whats-new` sono elencate in `chrome://chrome-urls`, ma non si aprono.

## Windows (Task 44)

Build `Static` v1.100.60, 2026-12-06, profilo nuovo, `node tests/ui-scan.mjs 9350` da Git Bash (senza `bwrap`: le policy di sistema stanno nel registro, vuoto su questo PC). Usare percorsi assoluti per `--user-data-dir`: quelli relativi il browser li risolve rispetto alla sua cartella.

| Voce | Esito |
|---|---|
| Pagine dei componenti rimossi (Rewards, Wallet, Leo, VPN, News, Talk, Playlist, Tor, SKU, feedback, updater) | Assenti, come su Linux |
| `lithen://brave-origin-startup/` (dialog di acquisto) | Si apriva con "Acquista Lithen": la patch `brave/0009` la toglieva solo su Linux. Corretto, ora assente anche su Windows |
| `lithen://glic` (Gemini in Chrome) | Si apriva e caricava `gemini.google.com/glic`: `kGlic` in Chromium è acceso di base su Windows e Mac. Corretto con la patch `chromium/0036`, ora assente come su Linux |
| `lithen://contextual-tasks` | Reindirizzava alla modalità IA di Google Search (`ContextualTasksUiService::HandleNavigation`, attivo perché `kContextualTasksSidePanel` è acceso di base su tutti i desktop). Decisione dell'utente del 2026-12-06: toglierla. Patch `chromium/0037` (funzione spenta su tutte le piattaforme), ora pagina d'errore come le altre rimosse. Vale anche per Linux: da confermare alla prossima build Linux |
| Impostazioni | Stesse voci di Linux: "applicazioni in background" spenta, copyright di Lithen in "Informazioni" |
| Stringhe con "Brave" (`tests/marchio/conta-brave.py`) | 0 non ammesse in inglese e italiano |
| Controlli a mano (menu, barra degli strumenti, barra laterale, menu del tasto destro, nuova scheda, niente Gemini né modalità IA) | ok, controllati dall'utente il 2026-12-06 |

## Da controllare a mano

Lo script non può vederli. Controllati dall'utente il 2026-11-05.

| Voce | Esito |
|---|---|
| Menu principale: niente Wallet, Leo, VPN, News, Playlist, Talk, Tor | ok |
| Barra degli strumenti: niente pulsanti di Rewards, Wallet, VPN, Leo | ok |
| Barra laterale e suoi pannelli: niente Leo, Wallet, News, Playlist, Talk | ok |
| Menu del tasto destro su una pagina: niente "Apri in Tor", Leo, Playlist | ok |
| Nuova scheda: nessun elemento che porti a Talk o ad altri componenti rimossi | ok |
