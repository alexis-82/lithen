#!/usr/bin/env python3
"""Conta le stringhe con "Brave" rimaste nei pacchetti delle lingue compilati.

uso: python3 -I tests/marchio/conta-brave.py [Static|Release]

Separa le occorrenze ammesse (attribuzioni e servizi esterni con il loro nome)
dalle altre, e stampa le seconde raggruppate. Esce con 1 se ci sono occorrenze
non ammesse.
"""
import collections
import os
import re
import sys

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "work", "src")
sys.path[:0] = [os.path.join(SRC, "tools", "grit"), os.path.join(SRC, "brave", "script")]
from grit.format import data_pack  # noqa: E402  pylint: disable=import-error

CONFIG = sys.argv[1] if len(sys.argv) > 1 else "Static"
# Ammessi: attribuzioni, servizi esterni di Brave ancora citabili, e l'attribuzione aggiunta.
AMMESSI = re.compile(r"Brave (?:Software|Authors|Search)|Ricerca (?:di )?Brave|software Brave|derived from Brave|derivato da Brave")
BRAVE = re.compile(r"\bBrave\b")


def testi(percorso):
    d = data_pack.ReadDataPack(percorso)
    for rid, dati in d.resources.items():
        try:
            yield rid, dati.decode("utf-8") if d.encoding == 1 else dati.decode("utf-16-le")
        except UnicodeDecodeError:
            continue


def main():
    totale_non_ammesse = 0
    for lingua in ("en-US", "it"):
        ammesse, altre = 0, collections.Counter()
        for _, t in testi(os.path.join(SRC, "out", CONFIG, "locales", f"{lingua}.pak")):
            if not BRAVE.search(t):
                continue
            resto = AMMESSI.sub("", t)
            if BRAVE.search(resto):
                altre[t.strip()[:90]] += 1
            else:
                ammesse += 1
        n = sum(altre.values())
        totale_non_ammesse += n
        print(f"{lingua}: {ammesse} stringhe con 'Brave' ammesse, {n} non ammesse")
        for t, c in altre.most_common(15):
            print(f"   {c:3} {t}")
    return 1 if totale_non_ammesse else 0


if __name__ == "__main__":
    sys.exit(main())
