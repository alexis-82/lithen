#!/usr/bin/env python3
"""Applica ai sorgenti di brave-core l'identità definita in branding/.

uso: apply-branding.py [--togli] [--controlla]

  (nessuna opzione)  genera dai file originali del tag (git HEAD) stringhe,
                     traduzioni, icone e nomi tecnici, e scrive solo i file
                     che cambiano. Rilanciabile; cambiare branding/ e
                     rilanciare sostituisce il nome precedente.
  --togli            riporta i file gestiti com'erano nel tag (prima di rebase).
  --controlla        non scrive nulla: dice quanti file cambierebbero.

Cosa cambia (Task 20-23):
  - stringhe: "Brave", "Brave Origin" e "Brave Browser" diventano NOME in tutti
    i .grd/.grdp di brave-core. Restano "Brave Software" e "Brave Authors"
    (attribuzioni) e "Brave Search" (servizio esterno che si può ancora scegliere).
    Le traduzioni seguono: l'identificativo di ogni traduzione è un'impronta del
    testo inglese, quindi viene ricalcolato come fa Brave per Origin
    (script/chromium-rebase-l10n.py) e il nome viene sostituito anche nel testo tradotto;
  - icone: i product_logo di Origin rigenerati da branding/logo.svg, e l'icona
    vettoriale di menu e finestre copiata da branding/product.icon;
  - nomi tecnici: cartella del profilo, file .desktop, pacchetto, file BRANDING,
    metadati dell'installer Linux, schema delle pagine interne (brave://);
  - attribuzione: al copyright della pagina "Informazioni" si aggiunge la
    riga di copyright riscritta: autori del fork come titolari, derivazione da
    Brave e Chromium, licenza, URL_SORGENTI ed EMAIL_BUG (in italiano nella traduzione it);
  - sfondo della nuova scheda: l'immagine predefinita di Brave (incorporata nel
    binario, usata finché non arriva il componente delle immagini, che il fork
    non scarica) sostituita da branding/sfondo.png, senza riga dei crediti;
  - sito: menu Aiuto verso URL_SUPPORTO, numero di versione verso SITO, pulsante
    per le donazioni (URL_DONAZIONI) nella pagina di benvenuto.
Brave copia poi questi file sopra Chromium a ogni build (build/commands/lib/branding.js).
"""
import importlib.util
import os
import re
import struct
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRAVE = os.path.join(ROOT, "work", "src", "brave")
GRIT_FP = os.path.join(ROOT, "work", "src", "tools", "grit", "grit", "extern", "FP.py")
BRANDING = os.path.join(ROOT, "branding")

# "Brave", "Brave Origin", "Brave Browser", ma non le attribuzioni né il servizio di ricerca.
NOME_BRAVE = re.compile(r"\bBrave(?: Origin| Browser)?\b(?! (?:Software|Authors|Search)\b)")
# Esclude i messaggi vuoti scritti come <message ... />, che altrimenti si unirebbero al successivo.
MESSAGGIO = re.compile(r"<message\b[^>]*(?<!/)>.*?</message>", re.S)
# Messaggio della pagina "Informazioni" a cui si aggiunge l'attribuzione (Task 23).
ATTRIBUZIONE = 'name="IDS_ABOUT_VERSION_COPYRIGHT"'
TRADUZIONE = re.compile(r'(<translation id=")(\d+)(">)(.*?)(</translation>)', re.S)
# Anche la cartella "brave": alcune risorse la indicano per nome invece che con
# il marchio in uso, ad esempio l'icona predefinita delle finestre nelle build
# non ufficiali (IDR_PRODUCT_LOGO_128_DEVELOPMENT, usata dai popup).
CARTELLE_ICONE = ("app/theme/brave_origin/", "app/theme/default_100_percent/brave_origin/",
                  "app/theme/default_200_percent/brave_origin/",
                  "app/theme/brave/", "app/theme/default_100_percent/brave/",
                  "app/theme/default_200_percent/brave/")
ICONA_QUADRATA = re.compile(r"/product_logo_(\d+)(_[a-z]+)?\.png$")
ICONA_CON_NOME = re.compile(r"/product_logo_(name_\d+(_white)?|white)\.png$")


def carica_env(percorso):
    valori = {}
    for riga in open(percorso, encoding="utf-8"):
        riga = riga.strip()
        if riga and not riga.startswith("#"):
            k, _, v = riga.partition("=")
            valori[k.strip()] = v.strip()
    for k in ("NOME", "NOME_PACCHETTO", "CARTELLA_PROFILO", "AUTORI", "SITO", "URL_SUPPORTO",
              "URL_DONAZIONI", "URL_SORGENTI", "EMAIL_SUPPORTO", "EMAIL_BUG"):
        if not valori.get(k):
            sys.exit(f"branding.env: manca {k}")
    if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", valori["NOME_PACCHETTO"]):
        sys.exit("branding.env: NOME_PACCHETTO deve avere solo minuscole, cifre e trattini")
    return valori


def revisione():
    """LITHEN_REVISION di config/version.env (Task 35b)."""
    for riga in open(os.path.join(ROOT, "config", "version.env"), encoding="utf-8"):
        k, _, valore = riga.strip().partition("=")
        if k == "LITHEN_REVISION":
            if not re.fullmatch(r"[1-9][0-9]*", valore):
                sys.exit(f"config/version.env: LITHEN_REVISION={valore!r} non è un intero positivo")
            return valore
    sys.exit("config/version.env: manca LITHEN_REVISION")


def carica_fp():
    spec = importlib.util.spec_from_file_location("grit_fp", GRIT_FP)
    modulo = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(modulo)
    return modulo


class Git:
    """Legge i file come sono nel tag (HEAD), non come sono ora sul disco."""

    def __init__(self, cartella):
        self.cartella = cartella
        self.file = subprocess.run(["git", "-C", cartella, "ls-files", "-z"], check=True,
                                   capture_output=True).stdout.decode().split("\0")
        self._cat = subprocess.Popen(["git", "-C", cartella, "cat-file", "--batch"],
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE)

    def originale(self, percorso):
        self._cat.stdin.write(f"HEAD:{percorso}\n".encode())
        self._cat.stdin.flush()
        intestazione = self._cat.stdout.readline().split()
        if intestazione[-1] == b"missing":
            raise FileNotFoundError(percorso)
        dati = self._cat.stdout.read(int(intestazione[2]))
        self._cat.stdout.read(1)
        return dati


def impronta(fp, messaggio):
    """Identificativo della traduzione, come get_fingerprint_for_xtb di Brave."""
    elem = ET.fromstring(messaggio)
    testo = elem.text or ""
    for ph in elem.findall("ph"):
        testo += ph.get("name").upper() + (ph.tail or "")
    testo = testo.strip()
    if testo.startswith("'''"):
        testo = testo[3:]
    if testo.endswith("'''"):
        testo = testo[:-3]
    valore = fp.FingerPrint(testo.strip())
    significato = elem.get("meaning")
    if significato:
        valore2 = fp.FingerPrint(significato)
        valore = valore2 + (valore << 1) + (1 if valore < 0 else 0)
    return str(valore & 0x7FFFFFFFFFFFFFFF)


def escape_xml(testo):
    return testo.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def stringhe(git, nome, autori, schema, url, email_bug, fp, risultato):
    """Sostituisce il nome nei messaggi; restituisce {vecchia impronta: nuova}.

    Al copyright della pagina "Informazioni" aggiunge, in inglese anche nelle
    traduzioni, la derivazione da Brave e Chromium e dove trovare i sorgenti."""
    mappa = {}
    # anche gli indirizzi brave:// citati nei testi (es. nota del benvenuto, avviso di Widevine)
    sostituisci = lambda t: NOME_BRAVE.sub(nome, t).replace("brave://", f"{schema}://")
    # Riga di copyright della pagina "Informazioni": titolari gli autori del fork,
    # Brave e Chromium solo come origine (decisione dell'utente del 2026-11-09).
    anno = '<ph name="YEAR">{0,date,y}<ex>2016</ex></ph>'
    copyright_en = escape_xml(
        f"{nome} is derived from Brave and Chromium, distributed under the Mozilla Public "
        f"License 2.0 and other open source licenses. Source code and patches: {url}. "
        f"Bug reports: {email_bug}.")
    copyright_it = escape_xml(
        f"{nome} è derivato da Brave e Chromium, distribuiti con licenza Mozilla Public "
        f"License 2.0 e altre licenze open source. Sorgenti e patch: {url}. "
        f"Segnalazioni: {email_bug}.")
    copyright_msg = f"Copyright © {anno} The {nome} Authors. {copyright_en}"
    copyright_xtb = {"it": f'Copyright © <ph name="YEAR"/> {escape_xml(autori)}. {copyright_it}',
                     None: f'Copyright © <ph name="YEAR"/> The {nome} Authors. {copyright_en}'}
    con_aggiunta = set()
    conservati = set()  # messaggi inglesi con "Brave" lasciato apposta (es. "Brave Search")
    for percorso in git.file:
        if not percorso.endswith((".grd", ".grdp")) or "node_modules/" in percorso:
            continue
        testo = git.originale(percorso).decode("utf-8")
        if not NOME_BRAVE.search(testo) and "brave://" not in testo:
            continue

        def cambia(m):
            vecchio = m.group(0)
            nuovo = sostituisci(vecchio)
            if ATTRIBUZIONE in vecchio:
                nuovo = re.sub(r"(>)\s*.*?(\s*</message>)$",
                               lambda f: f.group(1) + "\n            " + copyright_msg + f.group(2),
                               nuovo, flags=re.S)
            if nuovo == vecchio and "Brave" in vecchio:
                try:
                    conservati.add(impronta(fp, vecchio))
                except ET.ParseError:
                    pass
            if nuovo != vecchio:
                try:
                    mappa[impronta(fp, vecchio)] = impronta(fp, nuovo)
                except ET.ParseError:
                    return vecchio  # messaggio non analizzabile: lasciato com'è
                if ATTRIBUZIONE in vecchio:
                    con_aggiunta.add(impronta(fp, vecchio))
            return nuovo

        nuovo = MESSAGGIO.sub(cambia, testo)
        if nuovo != testo:
            risultato[percorso] = nuovo.encode("utf-8")
    for percorso in git.file:
        if not percorso.endswith(".xtb") or "node_modules/" in percorso:
            continue
        testo = git.originale(percorso).decode("utf-8")
        # Due messaggi diversi possono diventare uguali (es. "Brave X" e "Brave Browser X"):
        # grit rifiuta due traduzioni con lo stesso identificativo, quindi si tiene la prima.
        visti = {m.group(2) for m in TRADUZIONE.finditer(testo) if m.group(2) not in mappa}

        def traduci(m):
            if m.group(2) not in mappa:
                # Testo inglese senza "Brave" ma tradotto con "Brave" (es. "Brave Navigazione
                # sicura"): l'identificativo non cambia, si sostituisce solo il testo.
                if m.group(2) in conservati:
                    return m.group(0)
                return m.group(1) + m.group(2) + m.group(3) + sostituisci(m.group(4)) + m.group(5)
            if mappa[m.group(2)] in visti:
                return ""
            visti.add(mappa[m.group(2)])
            testo_tradotto = sostituisci(m.group(4))
            if m.group(2) in con_aggiunta:
                lingua = re.search(r"_([A-Za-z0-9-]+)\.xtb$", percorso).group(1)
                testo_tradotto = copyright_xtb.get(lingua, copyright_xtb[None])
            return m.group(1) + mappa[m.group(2)] + m.group(3) + testo_tradotto + m.group(5)

        nuovo = TRADUZIONE.sub(traduci, testo)
        if nuovo != testo:
            risultato[percorso] = nuovo.encode("utf-8")
    return mappa


def dimensioni_png(dati):
    if dati[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("non è un PNG")
    return struct.unpack(">II", dati[16:24])


def rendi(svg, larghezza, altezza, grigio=False):
    with tempfile.TemporaryDirectory() as d:
        sorgente, uscita = os.path.join(d, "in.svg"), os.path.join(d, "out.png")
        with open(sorgente, "w", encoding="utf-8") as f:
            f.write(svg)
        subprocess.run(["rsvg-convert", "-w", str(larghezza), "-h", str(altezza), "-f", "png",
                        "-o", uscita, sorgente], check=True)
        if grigio:
            subprocess.run(["magick", uscita, "-colorspace", "Gray", "-strip", uscita], check=True)
        return open(uscita, "rb").read()


def svg_con_nome(logo, nome, larghezza, altezza, bianco):
    """Logo a sinistra e nome a destra, nelle dimensioni dell'immagine originale."""
    interno = re.sub(r"^.*?<svg[^>]*>|</svg>\s*$", "", logo, flags=re.S)
    colore = "#ffffff" if bianco else "#1d2b33"
    # Dimensione del testo che entra nello spazio a destra del logo
    # (rsvg-convert non rispetta textLength); 0,62 è la larghezza media di un carattere.
    dim_testo = min(altezza * 0.55, (larghezza - altezza * 1.25) / (0.62 * max(len(nome), 1)))
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{larghezza}" height="{altezza}" '
            f'viewBox="0 0 {larghezza} {altezza}">'
            f'<svg x="0" y="0" width="{altezza}" height="{altezza}" viewBox="0 0 1024 1024">{interno}</svg>'
            f'<text x="{altezza * 1.15:.1f}" y="{altezza * 0.70:.1f}" font-family="sans-serif" '
            f'font-weight="600" font-size="{dim_testo:.1f}" fill="{colore}">{nome}</text></svg>')


def icone(git, nome, risultato):
    logo = open(os.path.join(BRANDING, "logo.svg"), encoding="utf-8").read()
    cache = {}
    for percorso in git.file:
        if not percorso.startswith(CARTELLE_ICONE):
            continue
        if percorso.endswith(("/product_logo.svg", "/product_logo_animation.svg")):
            risultato[percorso] = logo.encode("utf-8")
            continue
        quadrata, con_nome = ICONA_QUADRATA.search(percorso), ICONA_CON_NOME.search(percorso)
        if not (quadrata or con_nome):
            continue
        w, h = dimensioni_png(git.originale(percorso))
        grigio = percorso.endswith("_mono.png")
        chiave = (w, h, grigio, bool(con_nome), "white" in percorso)
        if chiave not in cache:
            if con_nome:
                cache[chiave] = rendi(svg_con_nome(logo, nome, w, h, "white" in percorso), w, h)
            else:
                cache[chiave] = rendi(logo, w, h, grigio)
        risultato[percorso] = cache[chiave]
    # Icona della scheda "Nuova scheda": Brave la sostituisce con il leone.
    for scala in ("default_100_percent", "default_200_percent"):
        for percorso in (f"build/chromium/resources/chrome/app/theme/{scala}/common/favicon_ntp.png",
                         # Quelle davvero usate dalla scheda, per tema chiaro e scuro (tab_data.cc).
                         f"components/resources/{scala}/favicon_ntp_dark.png",
                         f"components/resources/{scala}/favicon_ntp_light.png"):
            w, h = dimensioni_png(git.originale(percorso))
            risultato[percorso] = rendi(logo, w, h)
    # Pagina di benvenuto: logo grande in WebP e leone in SVG.
    benvenuto = "components/brave_welcome_ui/assets/brave_origin_logo@2x.webp"
    misura = subprocess.run(["magick", "identify", "-format", "%w %h", "webp:-"],
                            input=git.originale(benvenuto), capture_output=True, check=True)
    w, h = (int(x) for x in misura.stdout.split())
    png = rendi(logo, w, h)
    risultato[benvenuto] = subprocess.run(["magick", "png:-", "-define", "webp:lossless=true",
                                           "-strip", "webp:-"], input=png, capture_output=True,
                                          check=True).stdout
    risultato["components/brave_welcome_ui/components/images/lion_logo.svg"] = logo.encode("utf-8")
    # Icona vettoriale di menu e finestre di dialogo: non si ricava dall'SVG in automatico.
    vettoriale = open(os.path.join(BRANDING, "product.icon"), "rb").read()
    for percorso in ("components/vector_icons/brave_origin/product.icon",
                     "components/vector_icons/brave_origin/product_refresh.icon",
                     # Barra degli indirizzi (pagine chrome://, barra del browser predefinito):
                     # Brave le copia su chrome_product.icon e product*_old.icon.
                     "components/omnibox/browser/vector_icons/brave_origin/product.icon",
                     "components/omnibox/browser/vector_icons/brave_origin/product_chrome_refresh.icon",
                     # Notifiche.
                     "chromium_src/ui/message_center/vector_icons/product_old.icon"):
        risultato[percorso] = vettoriale


# Sfondo predefinito della nuova scheda: stesso nome di file di Brave, così
# risorse (.grd) e percorsi della pagina restano invariati.
SFONDO_NTP = "components/img/newtab/backgrounds/dylan-malval_sea-min.webp"


def sfondo(git, risultato):
    risultato[SFONDO_NTP] = subprocess.run(
        ["magick", os.path.join(BRANDING, "sfondo.png"), "-strip", "-quality", "90", "webp:-"],
        capture_output=True, check=True).stdout
    # Crediti della foto: con autore vuoto la pagina non mostra la riga "Foto di ...".
    sostituzioni_esatte(git, risultato, {
        "browser/resources/brave_new_tab_page_refresh/state/background_images/preloaded.json": [
            ('"author": "Dylan Malval"', '"author": ""'),
            ('"link": "https://www.instagram.com/vass_captures/"', '"link": ""')],
        "components/brave_new_tab_ui/data/backgrounds.ts": [
            ("'author': 'Dylan Malval'", "'author': ''"),
            ("'link': 'https://www.instagram.com/vass_captures/'", "'link': ''")],
    })


def sostituzioni_esatte(git, risultato, file_e_coppie):
    """Sostituzioni su testi noti; si ferma se il tag non li contiene più."""
    for percorso, coppie in file_e_coppie.items():
        testo = risultato.get(percorso, git.originale(percorso)).decode("utf-8")
        for vecchio, nuovo in coppie:
            if vecchio not in testo:
                sys.exit(f"{percorso}: non trovo {vecchio!r}; il tag è cambiato, aggiorna apply-branding.py")
            testo = testo.replace(vecchio, nuovo)
        risultato[percorso] = testo.encode("utf-8")


def nomi_tecnici(git, v, risultato):
    pkg, nome = v["NOME_PACCHETTO"], v["NOME"]
    schema = v["SCHEMA"]
    if not re.fullmatch(r"[a-z][a-z0-9]*", schema) or schema in ("chrome", "brave"):
        sys.exit(f"branding.env: SCHEMA={schema!r} non valido (minuscole e cifre, non chrome o brave)")
    info = "chromium_src/chrome/installer/linux/common/brave-origin/chromium-browser.info"
    appdata = "chromium_src/chrome/installer/linux/common/brave-origin/appdata.xml.template"
    # Nome a dominio rovesciato dal sito: https://www.lithen.it -> it.lithen.Lithen
    # (senza www, che cambierebbe l'identificativo dell'app e il nome del .desktop).
    dominio = re.sub(r"^https?://(www\.)?", "", v["SITO"]).strip("/").split("/")[0]
    rdn = ".".join(reversed(dominio.split("."))) + "." + nome
    descrizione = ("Brave Origin without automatic connections to Brave or Google: "
                   "Shields, privacy and speed of Brave, nothing else.")
    slogan_brave = ("Enjoy Brave's industry-leading privacy, adblock, and speed "
                    "(via Brave Shields), but minus the extra features.")
    screenshot_brave = ("  <screenshots>\n"
                        "    <screenshot type=\"default\">\n"
                        "      <image>https://www.brave.com/images/origin.png</image>\n"
                        "      <caption/>\n"
                        "    </screenshot>\n"
                        "  </screenshots>\n")
    coppie = {
        "chromium_src/chrome/common/chrome_paths_linux.cc": [
            ('"BraveSoftware/Brave-Origin"', f'"{v["CARTELLA_PROFILO"]}"')],
        "chromium_src/chrome/common/channel_info_posix.cc": [
            ('"brave-origin-dev.desktop"', f'"{pkg}-dev.desktop"'),
            ('"brave-origin-beta.desktop"', f'"{pkg}-beta.desktop"'),
            ('"brave-origin-nightly.desktop"', f'"{pkg}-nightly.desktop"'),
            ('"brave-origin.desktop"', f'"{pkg}.desktop"'),
            # Build non ufficiali (Static): senza questo KDE e GNOME associano la
            # finestra a brave-browser e mostrano l'icona di Brave.
            ('    return name;\n  }\n  return "brave-browser.desktop";\n#endif',
             f'    return name;\n  }}\n  return "{pkg}.desktop";\n#endif')],
        # Versione nella pagina "Informazioni": è scritta nel codice, non nelle stringhe.
        # Il suffisso -N è la revisione del fork sulla stessa versione di Brave.
        "browser/resources/settings/br/about_page.ts": [
            ("wrapper.textContent = `Brave ${braveVersion} ${build}`",
             f"wrapper.textContent = `{nome} ${{braveVersion}}-{revisione()} ${{build}}`"),
            # Il numero di versione portava alle note di versione di Brave.
            ("wrapper.setAttribute('href', 'https://brave.com/latest/')",
             f"wrapper.setAttribute('href', '{v['SITO']}')")],
        # Menu Aiuto, F1 e "Ricevi assistenza": il supporto di Brave non riguarda il fork.
        "chromium_src/chrome/common/url_constants.h": [
            ('kChromeHelpViaKeyboardURL[] =\n    "https://support.brave.app/";',
             f'kChromeHelpViaKeyboardURL[] =\n    "{v["URL_SUPPORTO"]}";'),
            ('kChromeHelpViaMenuURL[] = "https://support.brave.app/";',
             f'kChromeHelpViaMenuURL[] = "{v["URL_SUPPORTO"]}";'),
            ('kChromeHelpViaWebUIURL[] = "https://support.brave.app/";',
             f'kChromeHelpViaWebUIURL[] = "{v["URL_SUPPORTO"]}";')],
        # Pagina "Informazioni": istruzioni di compilazione e sorgenti di questa copia
        # portavano alla wiki e alle release di Brave. La versione diventa un'ancora.
        "browser/ui/webui/settings/brave_settings_localized_strings_provider.cc": [
            ('kBraveBuildInstructionsUrl[] =\n    u"https://github.com/brave/brave-browser/wiki";',
             f'kBraveBuildInstructionsUrl[] =\n    u"{v["URL_SORGENTI"]}";'),
            ('kBraveReleaseTagPrefix[] =\n    u"https://github.com/brave/brave-browser/releases/tag/v";',
             f'kBraveReleaseTagPrefix[] =\n    u"{v["URL_SORGENTI"]}#v";')],
        # Traduzione italiana di Brave: manca lo spazio tra i due collegamenti.
        "app/resources/brave_generated_resources_it.xtb": [
            ('compilare direttamente<ph name="END_LINK_BUILD_INSTRUCTIONS"/><ph name="BEGIN_LINK_SOURCE_CODE"/>',
             'compilare direttamente<ph name="END_LINK_BUILD_INSTRUCTIONS"/> <ph name="BEGIN_LINK_SOURCE_CODE"/>')],
        # Voce "Fai una donazione" nel menu Guida, con un comando gestito dal menu stesso.
        "browser/ui/toolbar/brave_app_menu_model.cc": [
            ('#include "ui/base/ui_base_features.h"\n',
             '#include "ui/base/ui_base_features.h"\n'
             '#include "brave/components/vector_icons/vector_icons.h"\n'
             '#include "ui/base/models/image_model.h"\n'
             '#include "ui/base/window_open_disposition.h"\n'
             '#include "ui/color/color_id.h"\n'
             '#include "url/gurl.h"\n'),
            ("namespace {\n\nclass BraveHelpMenuModel",
             "namespace {\n\n"
             "// Fork: voce per le donazioni nel menu Guida (URL_DONAZIONI di branding.env).\n"
             "constexpr int kForkDonateCommandId = 56990;\n"
             f'constexpr char kForkDonateUrl[] = "{v["URL_DONAZIONI"]}";\n\n'
             "class BraveHelpMenuModel"),
            ("    AddItemWithStringId(IDC_SHOW_BRAVE_WEBCOMPAT_REPORTER,\n"
             "                        IDS_SHOW_BRAVE_WEBCOMPAT_REPORTER);\n",
             "    AddItemWithStringId(IDC_SHOW_BRAVE_WEBCOMPAT_REPORTER,\n"
             "                        IDS_SHOW_BRAVE_WEBCOMPAT_REPORTER);\n"
             "    AddItem(kForkDonateCommandId, u\"Fai una donazione\");\n"
             "    SetIcon(GetItemCount() - 1,\n"
             "            ui::ImageModel::FromVectorIcon(kLeoHeartOutlineIcon,\n"
             "                                           ui::kColorMenuIcon, 16));\n"),
            ("void BraveAppMenuModel::ExecuteCommand(int id, int event_flags) {\n",
             "void BraveAppMenuModel::ExecuteCommand(int id, int event_flags) {\n"
             "  if (id == kForkDonateCommandId) {\n"
             "    browser()->OpenGURL(GURL(kForkDonateUrl),\n"
             "                        WindowOpenDisposition::kNewForegroundTab);\n"
             "    return;\n"
             "  }\n"),
            ("bool BraveAppMenuModel::IsCommandIdEnabled(int id) const {\n",
             "bool BraveAppMenuModel::IsCommandIdEnabled(int id) const {\n"
             "  if (id == kForkDonateCommandId) {\n"
             "    return true;\n"
             "  }\n")],
        # Pulsante per le donazioni nel primo passo della pagina di benvenuto.
        "components/brave_welcome_ui/components/welcome/index.tsx": [
            # Dopo i pulsanti, fuori dal ramo "browser predefinito bloccato da policy":
            # compare in entrambi i casi.
            ("        </S.ActionBox>\n",
             "          <Button\n"
             "            kind=\"outline\"\n"
             # Con href il pulsante Leo non passa target: si aprirebbe al posto del benvenuto.
             f"            onClick={{() => window.open('{v['URL_DONAZIONI']}', '_blank', 'noopener')}}\n"
             "            size=\"large\"\n"
             "          >\n"
             f"            Sostieni {nome} con una donazione\n"
             "          </Button>\n"
             "        </S.ActionBox>\n")],
        "chromium_src/chrome/browser/shell_integration_linux.cc": [
            ('browser.find("brave-origin")', f'browser.find("{pkg}")')],
        "build/config.gni": [
            ('  brave_dist_name = "brave-origin"\n', f'  brave_dist_name = "{pkg}"\n'),
            ('  brave_linux_package_name = "brave-origin"\n', f'  brave_linux_package_name = "{pkg}"\n')],
        info: [
            ('PACKAGE="brave-origin"', f'PACKAGE="{pkg}"'),
            # Nome dell'eseguibile in INSTALLDIR, quello che si vede nei processi.
            # La build resta out/*/brave: la sorgente la rimappa brave/0024.
            ("PROGNAME=brave", f"PROGNAME={nome.lower()}"),
            ("INSTALLDIR=/opt/brave.com/brave-origin", f"INSTALLDIR=/opt/{pkg}"),
            ("ENROLLMENTDIR=/etc/brave-origin/", f"ENROLLMENTDIR=/etc/{pkg}/"),
            ('MENUNAME="Brave Origin"', f'MENUNAME="{nome}"'),
            ('SHORTDESC="The web browser from Brave"', f'SHORTDESC="Web browser derived from Brave"'),
            ('MAINTNAME="Brave Software"', f'MAINTNAME="{v["AUTORI"]}"'),
            ('MAINTMAIL="support@brave.com"', f'MAINTMAIL="{v["EMAIL_SUPPORTO"]}"'),
            ('PRODUCTURL="https://brave.com/"', f'PRODUCTURL="{v["SITO"]}"'),
            # Descrizione del pacchetto in apt/dnf/pacman: era lo slogan di Brave.
            (f'FULLDESC="{slogan_brave}"', f'FULLDESC="{descrizione}"'),
            # Nome del file .desktop in /usr/share/applications: con quello di Brave
            # Origin i due pacchetti installerebbero lo stesso file.
            ('RDN="com.brave.Origin"', f'RDN="{rdn}"')],
        # Schema delle pagine interne (brave://): Brave lo mostra al posto di chrome://.
        # L'alias brave:// per i collegamenti rimasti nel codice è nella patch brave/0019.
        "components/constants/url_constants.h": [
            ('kBraveUIScheme[] = "brave";', f'kBraveUIScheme[] = "{schema}";')],
        "chromium_src/content/public/common/url_constants.h": [
            ('kBraveUIScheme[] = "brave";', f'kBraveUIScheme[] = "{schema}";')],
        "chromium_src/components/error_page/common/localized_error.cc": [
            ('kBraveUIScheme[] = "brave";', f'kBraveUIScheme[] = "{schema}";')],
        "browser/ui/brave_scheme_utils.cc": [
            ('kBraveSchema16[] = u"brave";', f'kBraveSchema16[] = u"{schema}";')],
        "chromium_src/content/browser/renderer_host/navigation_entry_impl.cc": [
            ('kBravePrefix[] = u"brave://";', f'kBravePrefix[] = u"{schema}://";')],
        "chromium_src/components/url_formatter/elide_url.cc": [
            ('origin.scheme() == "chrome" ? "brave" : origin.scheme()',
             f'origin.scheme() == "chrome" ? "{schema}" : origin.scheme()')],
        "chromium_src/components/search_engines/template_url_starter_pack_data.cc": [
            ('kBraveSchema[] = "brave://";', f'kBraveSchema[] = "{schema}://";')],
        appdata: [
            ("<id>brave-origin.desktop</id>", f"<id>{pkg}.desktop</id>"),
            ("<name>Brave Origin</name>", f"<name>{nome}</name>"),
            ("<developer_name>Brave Software</developer_name>",
             f"<developer_name>{v['AUTORI']}</developer_name>"),
            # Metadati AppStream letti dai centri software: niente contatti, pagine
            # o immagini di Brave (lo screenshot verrebbe scaricato da brave.com).
            ("<update_contact>support@brave.com</update_contact>",
             f"<update_contact>{v['EMAIL_SUPPORTO']}</update_contact>"),
            ("<summary>The minimalist browser from the makers of Brave</summary>",
             "<summary>Web browser derived from Brave</summary>"),
            (slogan_brave, descrizione),
            ('<url type="homepage">https://brave.com/</url>', f'<url type="homepage">{v["SITO"]}</url>'),
            (screenshot_brave, ""),
            ('<url type="bugtracker">https://github.com/brave/brave-browser/issues/</url>',
             f'<url type="bugtracker">mailto:{v["EMAIL_BUG"]}</url>'),
            ('<url type="help">https://support.brave.app/</url>', f'<url type="help">{v["URL_SUPPORTO"]}</url>')],
    }
    for canale in ("BRANDING", "BRANDING.beta", "BRANDING.development", "BRANDING.nightly"):
        percorso = f"app/theme/brave_origin/{canale}"
        testo = git.originale(percorso).decode("utf-8")
        nuovo = re.sub(r"^(PRODUCT_(?:FULL|SHORT)NAME=)Brave Origin", rf"\g<1>{nome}", testo, flags=re.M)
        nuovo = re.sub(r"^(PRODUCT_INSTALLER_(?:FULL|SHORT)NAME=)Brave Origin", rf"\g<1>{nome}", nuovo, flags=re.M)
        nuovo = re.sub(r"^(COMPANY_(?:FULL|SHORT)NAME=).*$", rf"\g<1>{v['AUTORI']}", nuovo, flags=re.M)
        risultato[percorso] = nuovo.encode("utf-8")
    sostituzioni_esatte(git, risultato, coppie)


def main(argv):
    togli, controlla = "--togli" in argv, "--controlla" in argv
    v = carica_env(os.path.join(BRANDING, "branding.env"))
    git = Git(BRAVE)
    risultato = {}
    mappa = stringhe(git, v["NOME"], v["AUTORI"], v["SCHEMA"], v["URL_SORGENTI"], v["EMAIL_BUG"], carica_fp(), risultato)
    icone(git, v["NOME"], risultato)
    sfondo(git, risultato)
    nomi_tecnici(git, v, risultato)

    scritti = 0
    for percorso, nuovo in sorted(risultato.items()):
        if togli:
            nuovo = git.originale(percorso)
        completo = os.path.join(BRAVE, percorso)
        attuale = open(completo, "rb").read() if os.path.exists(completo) else None
        if attuale != nuovo:
            scritti += 1
            if not controlla:
                with open(completo, "wb") as f:
                    f.write(nuovo)
    azione = "da cambiare" if controlla else ("riportati al tag" if togli else "scritti")
    print(f"marchio {'tolto' if togli else v['NOME']!r}: {len(risultato)} file gestiti, "
          f"{len(mappa)} traduzioni ricalcolate, {scritti} file {azione}")


if __name__ == "__main__":
    main(sys.argv[1:])
