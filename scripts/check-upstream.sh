#!/usr/bin/env bash
# Confronta il tag di brave-core fissato in config/version.env con l'ultima
# release stabile di Brave pubblicata su GitHub (brave/brave-browser).
#   scripts/check-upstream.sh
# Uscita: 0 aggiornato, 10 c'è una release più nuova, 2 errore.
# Le release stabili si riconoscono dal nome "Release vX.Y.Z (Chromium ...)":
# il flag "prerelease" di GitHub non è affidabile (molte nightly non lo hanno).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/version.env"
API="https://api.github.com/repos/brave/brave-browser/releases?per_page=100"

RISPOSTA="$(mktemp)"
trap 'rm -f "$RISPOSTA"' EXIT
curl -fsSL --retry 3 --max-time 30 -H 'Accept: application/vnd.github+json' "$API" -o "$RISPOSTA" || {
  echo "errore: impossibile leggere le release da GitHub" >&2
  exit 2
}

python3 -I - "$BRAVE_CORE_TAG" "$CHROMIUM_VERSION" "$RISPOSTA" <<'EOF'
import json, re, sys

fissato, chromium_fissato, risposta = sys.argv[1:4]
NOME = re.compile(r"^Release (v\d+\.\d+\.\d+) \(Chromium ([\d.]+)\)")

def versione(tag):
    return tuple(int(x) for x in tag.lstrip("v").split("."))

stabili = []
for r in json.load(open(risposta, encoding="utf-8")):
    m = NOME.match(r.get("name") or "")
    if m and not r.get("draft") and m.group(1) == r.get("tag_name"):
        stabili.append((versione(m.group(1)), m.group(1), m.group(2), r["published_at"][:10]))
if not stabili:
    print("errore: nessuna release stabile tra le ultime 100", file=sys.stderr)
    sys.exit(2)

_, ultima, chromium, data = max(stabili)
print(f"fissata: {fissato} (Chromium {chromium_fissato})")
print(f"ultima stabile: {ultima} (Chromium {chromium}), pubblicata il {data}")
if versione(ultima) > versione(fissato):
    salto = "nuova versione di Chromium" if chromium.split(".")[0] != chromium_fissato.split(".")[0] else "stessa versione principale di Chromium"
    print(f"NUOVA RELEASE: aggiornare con scripts/rebase.sh {ultima} ({salto})")
    sys.exit(10)
print("aggiornato")
EOF
