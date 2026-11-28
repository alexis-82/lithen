#!/usr/bin/env bash
# Processi dopo la chiusura dell'ultima finestra e voci di avvio automatico. HOME temporanea.
set -u
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Cartella dei profili di prova, fuori dal progetto.
P="${BRAVE_FORK_PROVE:-/tmp/brave-fork-prove}"
mkdir -p "$P"
T=$P/task14
BIN="${BIN:-$(cd "$S/../.." && pwd)/work/src/out/Static/brave}"
pausa() { timeout "$1" tail -f /dev/null; }
conta() { pgrep -fc -- "$T/" || true; }

chiudi_finestre() { # porta
  curl -s --max-time 5 "http://127.0.0.1:$1/json/list" | python3 -I -c "
import json,sys,urllib.request
for p in json.load(sys.stdin):
    if p['type']=='page':
        urllib.request.urlopen(f\"http://127.0.0.1:$1/json/close/{p['id']}\").read()
        print('chiusa', p['url'][:50])
"
}

scenario() { # nome porta argomenti...
  local nome=$1 porta=$2; shift 2
  echo "=== $nome"
  local P="$T/$nome"
  mkdir -p "$P/home/.config"
  HOME="$P/home" XDG_CONFIG_HOME="$P/home/.config" \
    bwrap --die-with-parent --dev-bind / / --tmpfs /etc/brave -- \
    "$BIN" --user-data-dir="$P/profilo" --remote-debugging-port="$porta" --no-first-run "$@" > "$P/log.txt" 2>&1 &
  local pid=$!
  pausa 25
  echo "processi con finestra aperta: $(conta)"
  node "$S/cdp-eval.mjs" "$porta" chrome://prefs-internals 2500 '(()=>{const t=document.body.innerText;const i=t.indexOf("\"background_mode\"");const m=i<0?null:t.slice(i).match(/"enabled":\s*\{[^}]*\}/);return "background_mode.enabled: "+(m?m[0].replace(/\s+/g," ").match(/"value":\s*\w+/)[0]:"assente");})()'
  chiudi_finestre "$porta"
  pausa 12
  local rimasti; rimasti=$(conta)
  echo "processi 12 s dopo l'ultima finestra: $rimasti"
  if [[ "$rimasti" != 0 ]]; then
    pgrep -fa -- "$T/" | cut -c1-110 | head -4
    curl -s --max-time 3 "http://127.0.0.1:$porta/json/list" | grep -cE '"type": "(page|background_page|service_worker)"'
    pkill -TERM -f -- "^$BIN --user-data-dir=$P/profilo "
  fi
  wait "$pid"; echo "uscita: $?"
  pausa 3
  echo "residui finali: $(conta)"
  echo "avvio automatico: $(find "$P/home" -path '*autostart*' 2>/dev/null | wc -l) voci"
  find "$P/home" -name '*.desktop' 2>/dev/null | cut -c1-100
}

echo "residui iniziali: $(pgrep -fc -- "$P/" || true)"
rm -rf "$T"; mkdir -p "$T/ext"
cat > "$T/ext/manifest.json" <<'EOF'
{"manifest_version": 2, "name": "Prova background", "version": "1.0",
 "permissions": ["background"], "background": {"scripts": ["bg.js"], "persistent": true}}
EOF
echo 'setInterval(() => {}, 10000);' > "$T/ext/bg.js"

scenario normale 9370
scenario estensione 9371 --load-extension="$T/ext" --disable-features=DisableLoadExtensionCommandLineSwitch,ExtensionManifestV2Unsupported,ExtensionManifestV2Disabled
grep -aE 'FATAL|Check failed' "$T"/*/log.txt | cut -c1-160 | head -4
echo fine
