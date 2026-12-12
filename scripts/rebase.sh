#!/usr/bin/env bash
# Porta il fork su un nuovo tag di brave-core.
#   scripts/rebase.sh vX.Y.Z
# Passi: toglie le patch del fork, sposta work/src/brave sul tag, aggiorna
# config/version.env, lancia `pnpm run sync` nel container (Chromium e dipendenze),
# riapplica le patch e si ferma elencando quelle in conflitto.
# Lungo: con un cambio di versione di Chromium il sync scarica molti GB.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=host.sh
source "$ROOT/scripts/host.sh"
TAG="${1:-}"
BRAVE="$ROOT/work/src/brave"
VERSION_ENV="$ROOT/config/version.env"
REPO=https://github.com/brave/brave-core.git

[[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "uso: $0 vX.Y.Z" >&2; exit 2; }
# shellcheck source=/dev/null
source "$VERSION_ENV"
if [[ "$TAG" == "$BRAVE_CORE_TAG" ]]; then
  echo "il fork è già su $TAG"
  exit 0
fi

echo "== 1/5 tolgo il marchio e le patch del fork"
"$PYTHON" -I "$ROOT/scripts/apply-branding.py" --togli
"$ROOT/scripts/apply-patches.sh" --togli
if [[ -n "$(git -C "$BRAVE" status --porcelain --untracked-files=no)" ]]; then
  echo "work/src/brave ha modifiche che non vengono dalle patch del fork:" >&2
  git -C "$BRAVE" status --short --untracked-files=no >&2
  echo "salvale in una patch o annullale, poi rilancia" >&2
  exit 1
fi

echo "== 2/5 brave-core su $TAG"
git -C "$BRAVE" fetch --depth 1 "$REPO" "refs/tags/$TAG:refs/tags/$TAG"
git -C "$BRAVE" checkout --detach "$TAG"

CHROMIUM="$("$PYTHON" -I -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["config"]["projects"]["chrome"]["tag"])' "$BRAVE/package.json")"
echo "== 3/5 config/version.env: $TAG, Chromium $CHROMIUM, revisione 1"
sed -i -e "s/^BRAVE_CORE_TAG=.*/BRAVE_CORE_TAG=$TAG/" -e "s/^CHROMIUM_VERSION=.*/CHROMIUM_VERSION=$CHROMIUM/" \
  -e "s/^LITHEN_REVISION=.*/LITHEN_REVISION=1/" "$VERSION_ENV"

echo "== 4/5 pnpm run sync (Chromium e dipendenze)"
# work/src è shallow: un fetch senza --depth scaricherebbe tutta la storia del tag.
# Lo prendo qui con --depth 1, poi lean_sync (config/brave.env) lo trova già in locale.
git -C "$ROOT/work/src" fetch --depth 1 --no-tags origin "+refs/tags/${CHROMIUM}:refs/tags/${CHROMIUM}"
# Il sync scrive la versione in chrome/VERSION secondo brave.env
# (ignore_patch_version_number): serve la configurazione del fork.
cp "$ROOT/config/brave.env" "$ROOT/work/src/brave/.env"
if ((HOST_WINDOWS)); then
  (cd "$BRAVE" && pnpm run sync --no-history)
else
  "$ROOT/scripts/container.sh" bash -c 'cd /work/src/brave && pnpm run sync --no-history'
fi

echo "== 5/5 riapplico le patch e il marchio del fork"
# Il marchio va applicato anche se qualche patch è in conflitto.
patch_ok=1
"$ROOT/scripts/apply-patches.sh" --continua || patch_ok=0
"$PYTHON" -I "$ROOT/scripts/apply-branding.py" || patch_ok=0
if [ "$patch_ok" = 0 ]; then
  cat >&2 <<EOF

Il tag è aggiornato ma alcune patch non si applicano (elenco sopra).
Per ognuna: applica a mano le modifiche ai nuovi sorgenti e rigenera la patch con git diff
(le patch di patches/chromium senza righe di Brave). Poi rilancia scripts/apply-patches.sh.
EOF
  exit 1
fi

cat <<EOF

Fork su $TAG (Chromium $CHROMIUM), tutte le patch applicate.
Prossimi passi:
  - se cambia la versione principale di Chromium: rilanciare le dipendenze di sistema
    nel container (scripts/init-sources.sh, parte install-build-deps)
  - scripts/build.sh Static, poi i dati accanto al binario:
    scripts/fetch-components.py, scripts/fetch-brave-data.sh, scripts/fetch-adblock-resources.sh,
    scripts/install-dictionaries.sh
  - prove: tests/network/sessione.sh e tests/confronto/
EOF
