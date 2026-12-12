# Prova della rete

Verifica il criterio G3 della spec: con un profilo nuovo il browser non contatta host di Brave, e gli altri host di servizio sono ammessi e motivati.

- `ammessi.txt`: host ammessi, ognuno con la sua motivazione. `*.brave.com`, `*.bravesoftware.com` e `*.brave.software` restano vietati anche se scritti qui.
- `pagine.txt`: pagine aperte durante la sessione. Le loro richieste non vanno in `ammessi.txt` (vedi sotto).
- `sessione.sh [URL...]`: avvia il browser con un profilo nuovo e la policy di sistema nascosta, apre le pagine, resta inattivo, chiude le schede via DevTools e analizza il NetLog. Gli URL passati come argomenti vengono aperti ma non contano come pagine della sessione.
- `analizza.py NETLOG [LISTA [PAGINE]]`: elenca gli host trovati nel NetLog (URL delle richieste, reindirizzamenti, risoluzioni DNS) e li confronta con la lista. `--autoverifica` controlla l'analisi su NetLog finti.

Le richieste fatte dalle pagine di `pagine.txt` non vanno in lista. L'analisi le riconosce dal sito principale che il NetLog registra per ogni richiesta (`network_isolation_key`). Un host è di pagina solo se tutte le sue richieste HTTP vengono da quei siti. Le risoluzioni DNS contano solo per gli host senza richieste HTTP, perché Shields risolve gli host delle pagine senza sito associato. Gli URL passati a `sessione.sh` come argomenti non sono in `pagine.txt`, quindi i loro host risultano fuori lista: è così che si prova che l'analisi fallisce.

Esito: `0` se tutto è ammesso, `1` se c'è un host fuori lista o vietato, `2` per errori (browser che non parte, crash, lista senza motivazione).

## Uso

```sh
tests/network/sessione.sh                         # sessione normale
tests/network/sessione.sh https://host-di-prova.example.net/   # deve fallire
INATTIVO_S=300 tests/network/sessione.sh          # inattività più lunga
python3 -I tests/network/analizza.py --autoverifica
```

Su Windows si lancia uguale da Git Bash: usa `out/Static/lithen.exe` e il profilo in `work/prove/rete/`. Non c'è `bwrap`: le policy di sistema stanno nel registro (`HKLM\SOFTWARE\Policies\Lithen`), vuoto su un PC senza Lithen installato.

## Limiti

- **Cosa vede:** solo il traffico del processo di rete del browser registrato nel NetLog. Non vede connessioni aperte fuori dallo stack di rete di Chromium. Per un controllo indipendente serve una cattura di sistema (per esempio `tcpdump`).
- **Cosa copre:** avvio, le pagine di `pagine.txt` e l'inattività. Una richiesta di servizio fatta a nome di una pagina, con il sito di quella pagina, verrebbe contata come navigazione (tranne verso Brave). Ricerca dalla barra degli indirizzi, Sync, download ed estensioni non sono nella sessione: restano alle prove manuali (Task 11g).
- **Riservatezza:** il NetLog resta in `$BRAVE_FORK_PROVE/rete/`, fuori dal repository, perché gli URL possono contenere chiavi. L'analisi stampa solo host e percorsi, mai le query.
