#!/usr/bin/env bash
# File di configurazione dei repository, da branding/branding.env e dalla chiave
# pubblica: uguali nei pacchetti (postinst/%post li copiano in apt e dnf, patch
# chromium/0030) e sul sito (comandi della pagina di installazione), così chi segue
# il sito e chi installa il pacchetto a mano finiscono con gli stessi file.
#   scripts/repo-config.sh CARTELLA
# Scrive in CARTELLA:
#   apt.sources  sorgente deb822  -> /etc/apt/sources.list.d/<pacchetto>.sources
#   yum.repo     repository dnf   -> /etc/yum.repos.d/<pacchetto>.repo
#   chiave.gpg   chiave binaria   -> /usr/share/keyrings/<pacchetto>.gpg (apt, pacman-key)
#   chiave.asc   chiave testuale  (rpm --import, gpgkey di dnf)
# Sul sito le due chiavi stanno in /<pacchetto>.gpg e /<pacchetto>.asc.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?cartella di uscita}"
valore() { sed -n "s/^$1=//p" "$ROOT/branding/branding.env"; }
NOME="$(valore NOME)"
PACCHETTO="$(valore NOME_PACCHETTO)"
SITO="$(valore SITO)"

mkdir -p "$OUT"
gpg --dearmor < "$ROOT/packaging/chiave-pubblica.asc" > "$OUT/chiave.gpg"
cp "$ROOT/packaging/chiave-pubblica.asc" "$OUT/chiave.asc"

cat > "$OUT/apt.sources" <<EOF
X-Repolib-Name: $NOME
Types: deb
URIs: $SITO/apt/
Suites: stable
Components: main
Architectures: amd64
Signed-By: /usr/share/keyrings/$PACCHETTO.gpg
EOF

# I .rpm non sono firmati uno per uno: con gpgcheck=0 dnf non lo chiede, e
# l'integrità viene da repomd.xml firmato (repo_gpgcheck), che contiene le somme
# dei pacchetti.
cat > "$OUT/yum.repo" <<EOF
[$PACCHETTO]
name=$NOME
baseurl=$SITO/rpm/
enabled=1
gpgcheck=0
repo_gpgcheck=1
gpgkey=$SITO/$PACCHETTO.asc
EOF
