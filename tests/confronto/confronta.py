#!/usr/bin/env python3
"""Confronta i risultati di esegui.sh su due browser.

uso: confronta.py FORK.json BRAVE.json

Esce con 0 se le prove deterministiche (script bloccati, elementi nascosti,
comportamento dell'impronta) danno lo stesso esito, 1 altrimenti. I conteggi
sui siti veri cambiano a ogni caricamento: sono stampati da valutare, non
fanno fallire il confronto.
"""
import json
import sys


def comportamento_impronta(r):
    """Riduce l'impronta a proprietà confrontabili tra browser.

    I valori grezzi sono casuali per sessione e per sito quando Brave li
    altera (farbling): si confronta se cambiano tra due siti, non il valore."""
    a, b = r["sito_a"]["impronta"], r["sito_b"]["impronta"]
    esito = {}
    for k in ("canvas", "audio", "webgl_pixel"):
        esito[f"{k}: cambia tra siti"] = a[k] != b[k]
    campioni = r["campioni_6_siti"]
    for i, k in enumerate(("deviceMemory", "hardwareConcurrency")):
        esito[f"{k}: cambia su 6 siti"] = len({str(c[i]) for c in campioni}) > 1
    for k in ("userAgent", "brands", "plugins", "lingue", "webgl_renderer", "schermo"):
        esito[f"{k}: valore"] = a[k]
    return esito


def righe(fork, brave):
    for sezione in ("script", "cosmetico"):
        for sito in ("sito_a", "sito_b"):
            for k, v in fork[sito][sezione].items():
                yield f"{sezione} {k} ({sito})", v, brave[sito][sezione].get(k)
    imp_f, imp_b = comportamento_impronta(fork), comportamento_impronta(brave)
    for k, v in imp_f.items():
        yield f"impronta {k}", v, imp_b.get(k)


def main(argv):
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    fork, brave = (json.load(open(p)) for p in argv[1:])
    for r in (fork, brave):
        for sito in ("sito_a", "sito_b"):
            if "errore" in r[sito]:
                print(f"errore in {r['nome']} {sito}: {r[sito]['errore']}", file=sys.stderr)
                return 2
    diverse = 0
    print(f"{'esito':<9} {'prova':<48} {'fork':<22} brave")
    for nome, vf, vb in righe(fork, brave):
        esito = "uguale" if vf == vb else "DIVERSO"
        diverse += vf != vb
        print(f"{esito:<9} {nome[:48]:<48} {str(vf)[:22]:<22} {str(vb)[:40]}")

    print("\nSiti veri (da valutare: pubblicità e richieste cambiano a ogni caricamento)")
    siti_b = {s["url"]: s["esito"] for s in brave["siti"]}
    for s in fork["siti"]:
        ef, eb = s["esito"], siti_b.get(s["url"])
        if not ef or not eb:
            print(f"  {s['url']}: misura mancante (fork {bool(ef)}, brave {bool(eb)})")
            continue
        print(f"  {s['url']}: bloccate fork {ef['bloccate']}/{ef['richieste']}, "
              f"brave {eb['bloccate']}/{eb['richieste']}")
        # Differenza vera solo se l'altro browser ha richiesto l'host e l'ha lasciato passare.
        for chi, mio, altro in (("fork", ef, eb), ("Brave", eb, ef)):
            solo = sorted(set(mio["host_bloccati"]) - set(altro["host_bloccati"]))
            passati = [h for h in solo if h in altro.get("host_permessi", [])]
            assenti = [h for h in solo if h not in passati]
            if passati:
                print(f"    bloccati solo da {chi}, lasciati passare dall'altro: {', '.join(passati)}")
            if assenti:
                print(f"    bloccati solo da {chi}, non richiesti dall'altro: {', '.join(assenti)}")
    print(f"\nprove deterministiche diverse: {diverse}")
    print(f"uscita dei browser: fork {fork['uscita']}, brave {brave['uscita']}")
    return 1 if diverse else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
