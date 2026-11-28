#!/usr/bin/env bash
# Misura CPU e memoria di un browser con profilo nuovo, in uno scope systemd dedicato.
#   tests/consumi/misura.sh NOME BINARIO
# Esempi:
#   tests/consumi/misura.sh fork work/src/out/Release/brave
#   tests/consumi/misura.sh origin /opt/brave-origin-bin/brave
# Pagina iniziale about:blank per entrambi (Origin e Lithen hanno pagine iniziali diverse).
# Fasi: avvio → riposo (RIPOSO_S) → apertura delle PAGINE → carico (CARICO_S) → riposo con
# schede aperte (RIPOSO_S). Scrive $BRAVE_FORK_PROVE/consumi/NOME-<ora>.json.
set -euo pipefail
QUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NOME="${1:?nome}"
BIN="${2:?binario}"
BASE="${BRAVE_FORK_PROVE:-/tmp/brave-fork-prove}/consumi"
P="$BASE/$NOME"
OUT="$BASE/$NOME-$(date +%H%M%S).json"
RIPOSO_S="${RIPOSO_S:-60}"
CARICO_S="${CARICO_S:-45}"
PORTA=9410
SCOPE="consumi-$NOME-$$"
PAGINE=(
  https://example.com/
  https://it.wikipedia.org/wiki/Chromium
  https://www.repubblica.it/
  https://www.corriere.it/
  https://www.ilmeteo.it/
  https://github.com/brave/brave-core
  https://www.youtube.com/
)

pausa() { timeout "$1" tail -f /dev/null || true; }
cg() { echo "/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/app.slice/$SCOPE.scope"; }

# Istantanea: CPU e memoria dei cgroup, somma di PSS/RSS e numero di processi.
foto() {
  local d; d=$(cg)
  python3 -I - "$d" "$1" "$BROWSER" <<'EOF'
import json, sys, os
d, fase, radice = sys.argv[1:]
# Il processo principale di Chromium si sposta in un suo scope (app-org.chromium.Chromium-PID):
# si uniscono i discendenti del processo avviato e i PID dello scope, e CPU e memoria si
# sommano su tutti i cgroup coinvolti.
figli = {}
for p in filter(str.isdigit, os.listdir("/proc")):
    try:
        figli.setdefault(int(open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()[1]), []).append(int(p))
    except OSError:
        pass
pids, coda = set(), [int(radice)]
while coda:
    x = coda.pop(); pids.add(x); coda += figli.get(x, [])
pids |= {int(x) for x in open(f"{d}/cgroup.procs").read().split()}
cgroups = {d}
for pid in pids:
    try:
        cgroups.add("/sys/fs/cgroup" + open(f"/proc/{pid}/cgroup").read().strip().split("::", 1)[1])
    except (OSError, IndexError):
        pass
cpu = mem = 0
for c in cgroups:
    cpu += int(next(l.split()[1] for l in open(f"{c}/cpu.stat") if l.startswith("usage_usec")))
    mem += int(open(f"{c}/memory.current").read()) // 1024
pss = rss = n = 0
for pid in pids:
    try:
        for l in open(f"/proc/{pid}/smaps_rollup"):
            if l.startswith("Pss:"): pss += int(l.split()[1])
            elif l.startswith("Rss:"): rss += int(l.split()[1])
        n += 1
    except OSError:
        pass  # processo uscito nel frattempo
print(json.dumps({"fase": fase, "cpu_us": cpu, "mem_cgroup_kb": mem,
                  "pss_kb": pss, "rss_kb": rss, "processi": n}))
EOF
}

[[ -x "$BIN" ]] || { echo "binario non trovato: $BIN" >&2; exit 2; }
rm -rf "${P:?}"
mkdir -p "$P/home/.config"
FOTO="$P/foto.jsonl"

T0=$(date +%s%N)
HOME="$P/home" XDG_CONFIG_HOME="$P/home/.config" \
  systemd-run --user --scope -q -u "$SCOPE" -- \
  bwrap --die-with-parent --dev-bind / / --tmpfs /etc/brave -- \
  "$BIN" --user-data-dir="$P/profilo" --remote-debugging-port="$PORTA" --no-first-run \
  --no-default-browser-check about:blank > "$P/log.txt" 2>&1 &
BROWSER=$!
until curl -s --max-time 1 "http://127.0.0.1:$PORTA/json/version" > /dev/null; do
  kill -0 "$BROWSER" 2>/dev/null || { echo "browser uscito all'avvio" >&2; exit 1; }
  pausa 0.1
done
PRONTO_MS=$(( ($(date +%s%N) - T0) / 1000000 ))
echo "$NOME: pronto in $PRONTO_MS ms, riposo $RIPOSO_S s"
foto avvio >> "$FOTO"
pausa "$RIPOSO_S"
foto riposo_vuoto >> "$FOTO"

for url in "${PAGINE[@]}"; do
  curl -s --max-time 5 -X PUT "http://127.0.0.1:$PORTA/json/new?$url" > /dev/null
  pausa 2
done
echo "$NOME: ${#PAGINE[@]} schede aperte, carico $CARICO_S s"
pausa "$CARICO_S"
foto schede_caricate >> "$FOTO"
pausa "$RIPOSO_S"
foto riposo_schede >> "$FOTO"

# Chiusura pulita: si chiudono le schede (SIGTERM non salva il profilo).
curl -s --max-time 5 "http://127.0.0.1:$PORTA/json/list" | python3 -I -c "
import json,sys,urllib.request
for p in json.load(sys.stdin):
    if p['type']=='page':
        try: urllib.request.urlopen(f'http://127.0.0.1:$PORTA/json/close/{p[\"id\"]}').read()
        except OSError: pass
"
for _ in $(seq 30); do kill -0 "$BROWSER" 2>/dev/null || break; pausa 1; done
kill -0 "$BROWSER" 2>/dev/null && kill -TERM "$BROWSER"
wait "$BROWSER" || true
PROFILO_KB=$(du -sk "$P/profilo" | cut -f1)

python3 -I - "$OUT" "$NOME" "$BIN" "$PRONTO_MS" "$PROFILO_KB" "$FOTO" <<'EOF'
import json, sys
out, nome, bin_, pronto, profilo, foto = sys.argv[1:]
f = [json.loads(r) for r in open(foto)]
json.dump({"nome": nome, "binario": bin_, "pronto_ms": int(pronto), "profilo_kb": int(profilo), "foto": f},
          open(out, "w"), indent=1)
print("scritto", out)
EOF
