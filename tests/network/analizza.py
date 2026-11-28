#!/usr/bin/env python3
"""Confronta gli host di un NetLog di Chromium con la lista ammessa.

uso: analizza.py NETLOG [LISTA_AMMESSI [PAGINE]]
     analizza.py --autoverifica

Le richieste fatte dalle pagine di PAGINE (riconosciute dal sito principale
registrato nel NetLog) non vanno messe in lista: sono navigazione, non
servizio. Gli host di Brave restano vietati anche lì.

Esce con 0 se ogni host contattato è ammesso, 1 se c'è un host non ammesso
o vietato, 2 per errori d'uso o di lettura. Stampa solo host e percorsi,
mai le query: possono contenere chiavi.
"""
import ipaddress
import json
import os
import sys
import tempfile
from urllib.parse import urlsplit

QUI = os.path.dirname(os.path.abspath(__file__))
LISTA_PREDEFINITA = os.path.join(QUI, "ammessi.txt")
PAGINE_PREDEFINITE = os.path.join(QUI, "pagine.txt")
VIETATI = ("brave.com", "bravesoftware.com", "brave.software")
# Schemi che non escono in rete.
SCHEMI_RETE = {"http", "https", "ws", "wss", "ftp"}


class ErroreLista(Exception):
    pass


def leggi_lista(percorso):
    regole = []
    with open(percorso, encoding="utf-8") as f:
        for n, riga in enumerate(f, 1):
            riga = riga.strip()
            if not riga or riga.startswith("#"):
                continue
            parti = riga.split(None, 1)
            if len(parti) < 2 or not parti[1].strip():
                raise ErroreLista(f"{percorso}:{n}: manca la motivazione per {parti[0]}")
            regole.append((parti[0].lower(), parti[1].strip()))
    return regole


def leggi_pagine(percorso):
    """Host delle pagine aperte dalla sessione."""
    host = set()
    with open(percorso, encoding="utf-8") as f:
        for riga in f:
            riga = riga.strip()
            if riga and not riga.startswith("#"):
                h, _ = host_da_url(riga)
                if h:
                    host.add(h)
    return host


def sito_principale(tipo, par):
    """Host del sito principale che ha causato l'evento, se il NetLog lo dice."""
    if tipo == "URL_REQUEST_START_JOB":
        chiave = par.get("network_isolation_key")
    elif tipo.startswith("HOST_RESOLVER"):
        chiave = par.get("network_anonymization_key")
    else:
        return None
    if not isinstance(chiave, str):
        return None
    primo = chiave.split(" ", 1)[0]
    h = urlsplit(primo).hostname if "://" in primo else None
    return h or ""  # "" = nessun sito (richiesta del browser)


def di_pagina(sito, pagine):
    return bool(sito) and any(p == sito or p.endswith("." + sito) for p in pagine)


def vietato(host):
    return any(host == d or host.endswith("." + d) for d in VIETATI)


def regola_per(host, regole):
    for modello, motivo in regole:
        if modello.startswith("*."):
            base = modello[2:]
            if host == base or host.endswith("." + base):
                return motivo
        elif host == modello:
            return motivo
    return None


def locale(host):
    if host in ("localhost",) or host.endswith(".localhost"):
        return True
    try:
        return ipaddress.ip_address(host.strip("[]")).is_loopback
    except ValueError:
        return False


def carica_netlog(percorso):
    with open(percorso, encoding="utf-8", errors="replace") as f:
        testo = f.read()
    try:
        return json.loads(testo), True
    except json.JSONDecodeError:
        # Browser chiuso male: il file resta senza la chiusura finale.
        testo = testo.rstrip().rstrip(",")
        for coda in ("]}", "}]}"):
            try:
                return json.loads(testo + coda), False
            except json.JSONDecodeError:
                pass
        raise


def host_da_url(url):
    try:
        p = urlsplit(url)
    except ValueError:
        return None, None
    if p.scheme not in SCHEMI_RETE or not p.hostname:
        return None, None
    return p.hostname.lower().rstrip("."), p.path or "/"


def raccogli(netlog, pagine=frozenset()):
    """Restituisce {host: {"conteggio", "percorsi", "fonti", "url", "dns"}}.

    "url" e "dns" contano, per richieste HTTP e risoluzioni DNS con sito
    principale noto, quante vengono dalle pagine della sessione e quante no."""
    nomi = {v: k for k, v in netlog.get("constants", {}).get("logEventTypes", {}).items()}
    trovati = {}

    def segna(host, percorso, fonte, sito=None):
        if not host or locale(host):
            return
        voce = trovati.setdefault(host, {"conteggio": 0, "percorsi": set(), "fonti": set(),
                                         "url": [0, 0], "dns": [0, 0]})
        voce["conteggio"] += 1
        if sito is not None:
            livello = "dns" if fonte.startswith("HOST_RESOLVER") else "url"
            voce[livello][0 if di_pagina(sito, pagine) else 1] += 1
        if percorso:
            voce["percorsi"].add(percorso)
        voce["fonti"].add(fonte)

    for ev in netlog.get("events", []):
        tipo = nomi.get(ev.get("type"), str(ev.get("type")))
        par = ev.get("params") or {}
        if not isinstance(par, dict):
            continue
        sito = sito_principale(tipo, par)
        for chiave in ("url", "original_url", "new_location"):
            v = par.get(chiave)
            if isinstance(v, str):
                h, p = host_da_url(v)
                segna(h, p, tipo, sito)
        # Risoluzioni DNS e connessioni senza URL (es. DoH, preconnessioni).
        v = par.get("host")
        if isinstance(v, str) and tipo.startswith("HOST_RESOLVER"):
            # "https://host:443" o "host:443"
            h = urlsplit(v if "://" in v else "//" + v).hostname
            segna(h and h.rstrip("."), None, tipo, sito)
    return trovati


def analizza(percorso_netlog, percorso_lista, percorso_pagine=None):
    regole = leggi_lista(percorso_lista)
    pagine = leggi_pagine(percorso_pagine) if percorso_pagine else set()
    netlog, completo = carica_netlog(percorso_netlog)
    trovati = raccogli(netlog, pagine)
    errori = 0
    if not completo:
        print("ATTENZIONE: NetLog troncato (browser chiuso male); analisi sulla parte presente")
    print(f"{'esito':<10} {'eventi':>9}  host")
    for host in sorted(trovati):
        voce = trovati[host]
        motivo = regola_per(host, regole)
        # Di pagina se tutte le richieste HTTP vengono dalle pagine. Il DNS conta
        # solo senza richieste HTTP: Shields risolve gli host delle pagine senza
        # sito associato (controllo dei CNAME), e quelle risoluzioni non sono servizio.
        pag, srv = voce["url"] if sum(voce["url"]) else voce["dns"]
        solo_pagina = pag > 0 and srv == 0
        if vietato(host):
            esito = "VIETATO"
            errori += 1
        elif motivo is None and solo_pagina:
            esito, motivo = "ok", "richiesto dalle pagine della sessione"
        elif motivo is None:
            esito = "NON AMMESSO"
            errori += 1
        else:
            esito = "ok"
        print(f"{esito:<10} {voce['conteggio']:>9}  {host}" + (f"  ({motivo})" if motivo and esito == "ok" else ""))
        if esito != "ok":
            for p in sorted(voce["percorsi"])[:5]:
                print(f"{'':<22}{p[:100]}")
    print(f"\nhost contattati: {len(trovati)}, fuori lista o vietati: {errori}")
    return 1 if errori else 0


def _netlog_finto(urls, completo=True):
    """urls: stringhe (richieste del browser) o coppie (url, sito principale)."""
    tipi = {"URL_REQUEST_START_JOB": 2, "HOST_RESOLVER_MANAGER_REQUEST": 3}
    eventi = []
    for u in urls:
        u, sito = u if isinstance(u, tuple) else (u, "null")
        if u.startswith("dns:"):
            eventi.append({"type": 3, "params": {"host": "https://" + u[4:],
                                                 "network_anonymization_key": "null"}})
            continue
        eventi.append({"type": 2, "params": {"url": u, "method": "GET",
                                             "network_isolation_key": f"{sito} {sito}"}})
    eventi.append({"type": 3, "params": {"host": "easylist.to"}})
    eventi.append({"type": 2, "params": {"url": "chrome://newtab/"}})
    eventi.append({"type": 2, "params": {"url": "http://127.0.0.1:8000/pagina.html"}})
    testo = json.dumps({"constants": {"logEventTypes": tipi}, "events": eventi})
    return testo if completo else testo[:-2] + ","


def autoverifica():
    """Verifica che l'analisi fallisca con un host non ammesso e passi senza."""
    base = ["https://easylist.to/easylist/easylist.txt?k=segreto",
            "https://raw.githubusercontent.com/a/b/lista.txt",
            ("https://www.pagina.example/", "https://pagina.example"),
            ("https://cdn.terzi.example/x.js", "https://pagina.example")]
    casi = [
        ("lista pulita", base, True, 0),
        ("host non ammesso inserito di prova", base + ["https://non-ammesso.example.net/x"], True, 1),
        ("host di Brave", base + ["https://variations.brave.com/seed"], True, 1),
        ("NetLog troncato con host non ammesso", base + ["https://non-ammesso.example.net/x"], False, 1),
        ("host di Brave richiesto da una pagina",
         base + [("https://search.brave.com/x", "https://pagina.example")], True, 1),
        ("host della pagina usato anche dal browser",
         base + ["https://cdn.terzi.example/servizio"], True, 1),
        ("DNS senza sito per un host della pagina",
         base + ["dns:cdn.terzi.example"], True, 0),
        ("solo DNS verso un host non ammesso",
         base + ["dns:solo-dns.example"], True, 1),
        ("pagina non elencata in pagine.txt",
         base + [("https://altra.example/", "https://altra.example")], True, 1),
    ]
    sbagliati = 0
    with tempfile.TemporaryDirectory() as d:
        lista = os.path.join(d, "ammessi.txt")
        pagine = os.path.join(d, "pagine.txt")
        with open(pagine, "w") as f:
            f.write("# prova\n{LOCALE}/pagina.html\nhttps://www.pagina.example/\n")
        with open(lista, "w") as f:
            f.write("easylist.to  prova\n*.githubusercontent.com  prova\n"
                    "variations.brave.com  scritto apposta: deve restare vietato\n")
        for nome, urls, completo, atteso in casi:
            log = os.path.join(d, "netlog.json")
            with open(log, "w") as f:
                f.write(_netlog_finto(urls, completo))
            with open(os.devnull, "w") as nulla:
                vecchio, sys.stdout = sys.stdout, nulla
                try:
                    ottenuto = analizza(log, lista, pagine)
                finally:
                    sys.stdout = vecchio
            esito = "ok" if ottenuto == atteso else "SBAGLIATO"
            sbagliati += esito != "ok"
            print(f"{esito:<10} {nome}: uscita {ottenuto}, attesa {atteso}")
        with open(lista, "a") as f:
            f.write("senza-motivo.example\n")
        try:
            leggi_lista(lista)
            print("SBAGLIATO  riga senza motivazione accettata")
            sbagliati += 1
        except ErroreLista:
            print("ok         riga senza motivazione rifiutata")
    return 1 if sbagliati else 0


def main(argv):
    if argv[1:] == ["--autoverifica"]:
        return autoverifica()
    if len(argv) not in (2, 3, 4):
        print(__doc__, file=sys.stderr)
        return 2
    try:
        return analizza(argv[1], argv[2] if len(argv) >= 3 else LISTA_PREDEFINITA,
                        argv[3] if len(argv) == 4 else PAGINE_PREDEFINITE)
    except (OSError, json.JSONDecodeError, ErroreLista) as e:
        print(f"errore: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
