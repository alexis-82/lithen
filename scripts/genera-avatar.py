#!/usr/bin/env python3
"""Genera gli avatar a icona del fork (patch brave/0028) dalle icone Leo di Brave.

uso: genera-avatar.py

Ogni avatar è un cerchio colorato con l'icona in bianco, nello stile di quelli
di Brave (288x288, app/theme/default_100_percent/common/avatars). Le icone Leo
hanno licenza MIT e sono già nei sorgenti (node_modules/@brave/leo/icons).
Nella griglia di scelta ci sono solo questi (patch 0028).
Dopo aver cambiato l'elenco, rigenerare anche la patch 0028.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRAVE = os.path.join(ROOT, "work", "src", "brave")
ICONE = os.path.join(BRAVE, "node_modules", "@brave", "leo", "icons")
USCITA = os.path.join(BRAVE, "app", "theme", "default_100_percent", "common", "avatars")
SEGNAPOSTO = [os.path.join(BRAVE, "build", "chromium", "resources", "chrome", "app", "theme",
                           d, "common", "profile_avatar_placeholder_large.png")
              for d in ("default_100_percent", "default_200_percent")]
LATO = 288

# nome del file, icona Leo, colore chiaro e scuro del gradiente.
AVATAR = [
    ("briefcase", "briefcase", "#f0a35e", "#b8612a"),
    ("home", "browser-home", "#5fc48b", "#258a55"),
    ("family", "user-accounts", "#f07da8", "#b83a6c"),
    ("study", "book-open-pages", "#7d9bf0", "#3a55b8"),
    ("music", "headphones", "#b98af0", "#7240b8"),
    ("shopping", "cart", "#f0cc5e", "#b88a1f"),
    ("code", "code", "#5ed2d6", "#1f8f94"),
    ("travel", "globe", "#5eb4f0", "#2a72b8"),
    ("finance", "bank", "#8fd17a", "#4f8f3a"),
    ("private", "lock", "#8a96a3", "#4a5561"),
]


def svg(icona, chiaro, scuro):
    sorgente = open(os.path.join(ICONE, icona + ".svg"), encoding="utf-8").read()
    # Contenuto dell'icona (viewBox 24x24) con ogni riempimento in bianco.
    interno = re.search(r"<svg[^>]*>(.*)</svg>", sorgente, re.S).group(1)
    interno = re.sub(r'fill="(?!none)[^"]*"', 'fill="#fff"', interno)
    scala = LATO * 0.5 / 24
    spostamento = (LATO - 24 * scala) / 2
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{LATO}" height="{LATO}">'
            f'<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">'
            f'<stop offset="0" stop-color="{chiaro}"/><stop offset="1" stop-color="{scuro}"/>'
            f'</linearGradient></defs>'
            f'<circle cx="{LATO / 2}" cy="{LATO / 2}" r="{LATO / 2}" fill="url(#g)"/>'
            f'<g transform="translate({spostamento} {spostamento}) scale({scala})">{interno}</g>'
            f'</svg>')


def disegna(destinazione, icona, chiaro, scuro):
    subprocess.run(["rsvg-convert", "-w", str(LATO), "-h", str(LATO), "-f", "png",
                    "-o", destinazione], input=svg(icona, chiaro, scuro).encode(),
                   check=True)
    subprocess.run(["magick", destinazione, "-strip", destinazione], check=True)
    print(destinazione)


def main():
    if not os.path.isdir(ICONE):
        sys.exit(f"mancano le icone Leo in {ICONE}: serve il sync dei sorgenti")
    for nome, icona, chiaro, scuro in AVATAR:
        disegna(os.path.join(USCITA, f"avatar_lithen_{nome}.png"), icona, chiaro, scuro)
    # Segnaposto dei profili senza avatar scelto (es. il primo): non è nella
    # griglia, ma sostituisce quello di Brave.
    for destinazione in SEGNAPOSTO:
        disegna(destinazione, "user", "#a3adb8", "#5f6b78")


if __name__ == "__main__":
    main()
