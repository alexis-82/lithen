#!/usr/bin/env python3
"""Scarica i componenti di sicurezza di Chromium per la release, verificandone la firma.

Gira solo sul PC del manutentore: gli utenti ricevono i file con il pacchetto.
Uso: scripts/fetch-components.py [Static|Release]
"""
import hashlib
import json
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.request
import uuid
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
UPDATE_URL = "https://update.googleapis.com/service/update2/json"
USER_AGENT = "fork-release-script"
MAX_UNPACKED_BYTES = 500 * 1024 * 1024

# Cartella attesa dal browser -> identificativo del componente.
COMPONENTS = {
    "CertificateRevocation": "hfnkpimlhhgieaddgfemjhofmfblmnib",
    "PKIMetadata": "efniojlnjndmcbiieegkicadnoecjjef",
    "FileTypePolicies": "khaoiebndkojlmppeemjhbpbandiljpe",
    "SafetyTips": "jflookgnkcckhobaglndicnbbgbonegd",
    "SSLErrorAssistant": "giekcmmlnklenlaomppkphknjmnnpneh",
    "Crowd Deny": "ggkkehgbnfjpeggfpleeakpidbkibbmn",
    "ZxcvbnData": "ojhpjlocmbogdgmfpkhlaaeamibhnphh",
}

# Piattaforma dichiarata al server degli aggiornamenti: quella su cui gira lo script,
# cioè quella della build accanto a cui vanno i componenti.
OS = ({"os": "win", "arch": "x64", "platform": "Windows"} if sys.platform == "win32"
      else {"os": "linux", "arch": "x86_64", "platform": "Linux"})


class Rejected(Exception):
    """Il pacchetto non supera le verifiche."""


def chromium_version():
    for line in (ROOT / "config/version.env").read_text().splitlines():
        if line.startswith("CHROMIUM_VERSION="):
            return line.split("=", 1)[1].strip()
    raise SystemExit("CHROMIUM_VERSION mancante in config/version.env")


def check_for_updates(app_id, version):
    body = {
        "request": {
            "@os": OS["os"],
            "@updater": "chromiumcrx",
            "acceptformat": "crx3",
            "app": [{"appid": app_id, "enabled": True, "updatecheck": {}, "version": "0.0.0.0"}],
            "arch": OS["arch"],
            "os": {"arch": "x86_64", "platform": OS["platform"]},
            "prodversion": version,
            "protocol": "3.1",
            "requestid": "{%s}" % uuid.uuid4(),
            "sessionid": "{%s}" % uuid.uuid4(),
            "updaterversion": version,
        }
    }
    request = urllib.request.Request(
        UPDATE_URL,
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "User-Agent": USER_AGENT},
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        text = response.read().decode()
    # La risposta ha un prefisso anti-XSSI prima del JSON.
    return json.loads(text[text.index("{"):])["response"]["app"][0]


def download_url(app):
    check = app.get("updatecheck", {})
    if check.get("status") != "ok":
        raise Rejected(f"stato della risposta: {check.get('status')}")
    package = check["manifest"]["packages"]["package"][0]
    bases = [u["codebase"] for u in check["urls"]["url"]]
    secure = [b for b in bases if b.startswith("https://")]
    if not secure:
        raise Rejected("nessun indirizzo HTTPS disponibile")
    return secure[0] + package["name"], package["hash_sha256"]


def fetch(url, target):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=300) as response, open(target, "wb") as out:
        shutil.copyfileobj(response, out)


def proto_fields(data):
    """Decodifica i campi di un messaggio protobuf: (numero, valore)."""
    pos = 0

    def varint():
        nonlocal pos
        value = shift = 0
        while True:
            byte = data[pos]
            pos += 1
            value |= (byte & 0x7F) << shift
            if not byte & 0x80:
                return value
            shift += 7

    while pos < len(data):
        key = varint()
        number, wire = key >> 3, key & 7
        if wire == 0:
            yield number, varint()
        elif wire == 2:
            size = varint()
            yield number, data[pos:pos + size]
            pos += size
        else:
            raise Rejected(f"campo protobuf inatteso, tipo {wire}")


def crx_id(public_key):
    digest = hashlib.sha256(public_key).digest()[:16]
    return "".join(chr(ord("a") + (b >> 4)) + chr(ord("a") + (b & 15)) for b in digest)


def signature_valid(public_key, signature, message, work):
    der, pem, sig, msg = (work / n for n in ("key.der", "key.pem", "sig.bin", "msg.bin"))
    der.write_bytes(public_key)
    sig.write_bytes(signature)
    msg.write_bytes(message)
    converted = subprocess.run(
        ["openssl", "pkey", "-pubin", "-inform", "DER", "-in", str(der), "-out", str(pem)],
        capture_output=True,
    )
    if converted.returncode != 0:
        return False
    verified = subprocess.run(
        ["openssl", "dgst", "-sha256", "-verify", str(pem), "-signature", str(sig), str(msg)],
        capture_output=True,
    )
    return verified.returncode == 0


def verify_crx(data, app_id, work):
    """Verifica la firma CRX3 fatta con la chiave da cui deriva l'identificativo."""
    if data[:4] != b"Cr24" or struct.unpack("<I", data[4:8])[0] != 3:
        raise Rejected("non è un pacchetto CRX3")
    header_size = struct.unpack("<I", data[8:12])[0]
    header = data[12:12 + header_size]
    archive = data[12 + header_size:]

    proofs = []
    signed_data = None
    for number, value in proto_fields(header):
        if number in (2, 3):  # sha256_with_rsa, sha256_with_ecdsa
            proofs.append(dict(proto_fields(value)))
        elif number == 10000:
            signed_data = value
    if signed_data is None:
        raise Rejected("dati firmati assenti")

    declared = dict(proto_fields(signed_data)).get(1, b"")
    message = (
        b"CRX3 SignedData\x00" + struct.pack("<I", len(signed_data)) + signed_data + archive
    )
    for proof in proofs:
        key, signature = proof.get(1), proof.get(2)
        if key is None or signature is None or crx_id(key) != app_id:
            continue
        if hashlib.sha256(key).digest()[:16] != declared:
            raise Rejected("identificativo dichiarato diverso dalla chiave")
        if signature_valid(key, signature, message, work):
            return archive
        raise Rejected("firma non valida")
    raise Rejected("nessuna firma con la chiave attesa")


def unpack(archive_path, target):
    with zipfile.ZipFile(archive_path) as archive:
        total = sum(info.file_size for info in archive.infolist())
        if total > MAX_UNPACKED_BYTES:
            raise Rejected(f"contenuto troppo grande: {total} byte")
        archive.extractall(target)


def install(folder, app_id, version, out_dir):
    with tempfile.TemporaryDirectory(dir=out_dir) as temp:
        work = pathlib.Path(temp)
        app = check_for_updates(app_id, version)
        url, expected_hash = download_url(app)
        crx = work / "package.crx"
        fetch(url, crx)
        data = crx.read_bytes()
        if hashlib.sha256(data).hexdigest() != expected_hash:
            raise Rejected("hash diverso da quello dichiarato")
        archive = verify_crx(data, app_id, work)
        zip_path = work / "package.zip"
        zip_path.write_bytes(archive)
        unpacked = work / "unpacked"
        unpack(zip_path, unpacked)
        component_version = json.loads((unpacked / "manifest.json").read_text())["version"]

        destination = out_dir / folder
        if destination.exists():
            shutil.rmtree(destination)
        shutil.move(str(unpacked), destination)
        destination.chmod(0o755)
        return component_version


def main():
    config = sys.argv[1] if len(sys.argv) > 1 else "Static"
    out_dir = ROOT / "work/src/out" / config
    if not out_dir.is_dir():
        raise SystemExit(f"Cartella di build assente: {out_dir}")
    version = chromium_version()
    failures = 0
    for folder, app_id in COMPONENTS.items():
        try:
            print(f"{folder}: {install(folder, app_id, version, out_dir)}")
        except Exception as error:  # Ogni componente è indipendente: si riporta tutto alla fine.
            failures += 1
            print(f"{folder}: ERRORE {error}", file=sys.stderr)
    if failures:
        raise SystemExit(f"{failures} componenti non aggiornati")


if __name__ == "__main__":
    main()
