# Lithen

Browser derivato da Brave Origin, per Linux x86-64, destinato a una cerchia ristretta.

Questo repository non contiene i sorgenti di Brave o Chromium: contiene versione fissata, configurazione, patch, marchio, script, packaging e test. I sorgenti vengono scaricati in `work/`, esclusa da git.

| Cartella | Contenuto |
|---|---|
| `config/` | Tag di Brave e versione di Chromium (`version.env`), argomenti di build, versioni dei dati |
| `patches/` | Patch a brave-core (`brave/`) e a Chromium (`chromium/`), applicate in ordine |
| `branding/` | Nome, logo e testi; applicati da `scripts/apply-branding.py` |
| `scripts/` | Sorgenti, build in container, dati accanto al binario, pacchetti, firma |
| `packaging/` | PKGBUILD per Arch e chiave pubblica di firma delle release |
| `tests/` | Prove di rete, marchio, Shields e consumi |

## Requisiti

- Podman senza root.
- Circa 150 GB liberi.

## Build

```sh
scripts/container.sh --build       # immagine Ubuntu 22.04 con Git, Node e pnpm del tag
scripts/fetch-sources.sh           # brave-core sul tag di config/version.env
scripts/init-sources.sh            # Chromium e dipendenze
scripts/build.sh Release           # patch, marchio e compilazione con PGO (circa 17-19 h)

# Dati accanto al binario: il browser non li scarica da Brave o da Google
python3 scripts/fetch-components.py Release
scripts/fetch-brave-data.sh Release
scripts/fetch-adblock-resources.sh Release
scripts/install-dictionaries.sh Release

scripts/package.sh                 # .deb, .rpm e Arch in work/dist/<versione>-<revisione>/
scripts/sign-release.sh            # SHA256SUMS.asc e firme dei pacchetti Arch
```

`scripts/build.sh Static` fa una build di sviluppo, senza PGO.

## Aggiornare a una nuova versione di Brave

```sh
scripts/rebase.sh v1.X.Y           # tag di brave-core: aggiorna config/version.env e i sorgenti
```

Poi si ricompila. Le patch che non si applicano vanno corrette in `patches/`.

## Licenza

Brave è distribuito con licenza Mozilla Public License 2.0, Chromium con licenza BSD a 3 clausole. Le patch seguono la licenza del file che modificano; script, test e il resto di questo repository sono sotto MPL-2.0 (`LICENSE`). Dettagli in `NOTICE`.
