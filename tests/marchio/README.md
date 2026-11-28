# Prova del marchio

Verifica i Task 20-23 (nome, logo, nomi tecnici, attribuzione) su un binario compilato.

```sh
tests/marchio/verifica.sh                      # build Static
tests/marchio/verifica.sh work/src/out/Release/brave
python3 -I tests/marchio/conta-brave.py        # solo le stringhe
```

- `conta-brave.py`: legge i pacchetti delle lingue (`locales/en-US.pak`, `locales/it.pak`) e conta le stringhe con "Brave". Sono ammesse le attribuzioni ("Brave Software", "Brave Authors", "derived from Brave", "derivato da Brave") e il servizio Brave Search ("Brave Search", "Ricerca Brave"). Esce con 1 se ne resta qualcun'altra.
- `verifica.sh`: stringhe, cartella del profilo predefinita con una HOME temporanea, e catture di pagina "Informazioni", `chrome://version`, impostazioni, benvenuto e nuova scheda in `$BRAVE_FORK_PROVE/marchio/`.
- `cattura.mjs`: cattura di una pagina via DevTools.

Le catture vanno guardate a occhio: i testi scritti nel codice delle pagine (non nelle stringhe) e le immagini non si possono contare in automatico.

Il marchio si cambia in `branding/` e si applica con `scripts/apply-branding.py`, che `scripts/build.sh` lancia a ogni build.
