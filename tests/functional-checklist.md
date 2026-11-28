# Checklist funzionale: confronto con Brave

Confronta il fork con Brave Origin ufficiale della stessa versione (1.98.63, `/opt/brave-origin-bin/brave`) su adblock e protezione dall'impronta digitale. Criterio del Task 18: esiti equivalenti su tutte le prove, o differenze elencate e accettate dall'utente.

## Come si esegue

```sh
tests/confronto/esegui.sh fork work/src/out/Static/brave
tests/confronto/esegui.sh brave /opt/brave-origin-bin/brave
python3 -I tests/confronto/confronta.py /tmp/brave-fork-prove/confronto/fork.json /tmp/brave-fork-prove/confronto/brave.json
```

Ogni browser parte con profilo nuovo, policy di sistema nascosta e Shields ai valori predefiniti. Aspetta 240 s per le liste (`AVVIO_S`), poi esegue le prove. Circa 6 minuti per browser.

## Prove definite

| # | Prova | Dove | Esito atteso |
|---|---|---|---|
| 1 | Script di terzi noti alle liste: Google AdSense, DoubleClick GPT, Google Analytics, Google Tag Manager, Facebook Pixel, Hotjar, Scorecard Research, Criteo, Taboola | `tests/confronto/prove.html`, su `127.0.0.1` e `localhost` | Stesso esito (caricato o bloccato) per ogni script nei due browser |
| 2 | Script di controllo (jQuery da `code.jquery.com`) | idem | Caricato in entrambi |
| 3 | Elementi con nomi pubblicitari generici (`.adsbygoogle`, `.ad-banner`, `#ad_300x250`, `.advertisement`) e un elemento normale | idem | Stessa visibilità nei due browser |
| 4 | Impronta canvas, audio, pixel WebGL, `hardwareConcurrency`, `deviceMemory` | idem, confrontando i due siti | Stesso comportamento: il valore cambia o non cambia tra siti in entrambi |
| 5 | User agent, marchi di `userAgentData`, plugin, lingue, renderer WebGL, schermo | idem | Stesso valore |
| 6 | Richieste bloccate su siti veri: Repubblica, Corriere, Il Meteo | rete | Da valutare: numeri simili e nessun host importante bloccato da uno solo |

Sui siti veri le richieste cambiano a ogni caricamento (aste pubblicitarie, contenuti a rotazione), quindi la prova 6 non è deterministica: si guardano ordine di grandezza e host bloccati da uno solo dei due.

**Nota sulla prova 1:** "caricato" non vuol dire per forza che lo script vero sia arrivato. Le liste possono sostituirlo con uno script vuoto innocuo (es. Google Analytics, Tag Manager, AdSense), e la pagina vede un caricamento riuscito. Conta che l'esito sia lo stesso nei due browser.

## Esiti

2026-11-06, dopo le correzioni: 41 prove deterministiche su 41 uguali con 120 s di attesa. Sui siti veri il fork blocca in più alcune richieste sul sito stesso: differenza accettata dall'utente, ripensabile (vedi `docs/verifica-servizi.md`). Dettagli nella sezione "Confronto con Brave su adblock e impronta" di `docs/verifica-servizi.md`.
