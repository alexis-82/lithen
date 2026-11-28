#!/usr/bin/env bash
# Solo per provare la build sul PC di sviluppo: crea in ~/.local/share/applications
# il file .desktop del fork, con nome e icona di branding/. Senza, KDE e GNOME
# non trovano un'applicazione con quel nome e mostrano l'icona di Brave del tema
# (l'eseguibile si chiama "brave"). I pacchetti (Task 25) installano il loro.
#   scripts/install-desktop-dev.sh [Static|Release]   crea il file
#   scripts/install-desktop-dev.sh --togli            lo cancella
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
valore() { sed -n "s/^$1=//p" "$ROOT/branding/branding.env"; }
PACCHETTO="$(valore NOME_PACCHETTO)"
NOME="$(valore NOME)"
FILE="${XDG_DATA_HOME:-$HOME/.local/share}/applications/$PACCHETTO.desktop"

if [[ "${1:-}" == "--togli" ]]; then
  rm -f "$FILE"
  echo "tolto $FILE"
  exit 0
fi

BIN="$ROOT/work/src/out/${1:-Static}/brave"
[[ -x "$BIN" ]] || { echo "binario non trovato: $BIN" >&2; exit 1; }
mkdir -p "$(dirname "$FILE")"
cat > "$FILE" <<EOF
[Desktop Entry]
Type=Application
Name=$NOME (prova)
Comment=Build di prova del fork
Exec=$BIN %U
Icon=$ROOT/branding/logo.svg
StartupWMClass=$PACCHETTO
Categories=Network;WebBrowser;
NoDisplay=true
EOF
command -v update-desktop-database > /dev/null && update-desktop-database "$(dirname "$FILE")" || true
echo "creato $FILE"
