# Strumenti di prova

Script usati nelle verifiche dei servizi di rete. Pilotano il browser via DevTools: il browser va avviato con `--remote-debugging-port`.

- `cdp-eval.mjs PORTA URL ATTESA_MS 'JS'`: apre una scheda, valuta il codice e stampa il risultato.
- `cdp-shot.mjs PORTA FILE.png`: cattura la prima pagina aperta.
- `inventario.mjs PORTA`: elenca i componenti e il loro stato.
- `liste-verifica.mjs PORTA CARTELLA NOME`: motore adblock, blocco di rete e avviso cookie di Google.
- `rete-reale.mjs PORTA`: mostra se le richieste bloccate vanno davvero in rete.
- `privacy-prova.mjs PORTA`: filtro dei parametri e debounce.
- `sb-diag.mjs PORTA`: stato reale di Safe Browsing.
- `task9-passphrase.sh`, `task14.sh`, `task15a.sh`, `task15b.sh`: scenari completi di Sync a file, processi in background e conflitti.

Gli scenari creano i profili in `$BRAVE_FORK_PROVE` (predefinito `/tmp/brave-fork-prove`) e usano solo dati finti.

## Regole emerse dalle prove

- Avviare il browser con `bwrap --dev-bind / / --tmpfs /etc/brave --` per nascondere la policy di sistema del PC di sviluppo, che altrimenti falsa i risultati.
- Chiudere il browser chiudendo le schede via DevTools, non con `SIGTERM`: con `SIGTERM` Chromium esce senza smontare il profilo.
- Questa build ha i DCHECK attivi: un'uscita con codice 134 è un crash, e la causa è nel registro (`--enable-logging=stderr`).
- I log di rete con l'opzione `Everything` possono contenere chiavi o cookie: non vanno messi nel repository.
