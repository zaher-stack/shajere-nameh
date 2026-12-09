import sqlite3
import json
import gzip
import os
import hashlib
import base64
import zipfile

BASE = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(BASE, "family-app", "data", "family.db")
DB_ZIP = DB + ".zip"
if not os.path.exists(DB) and os.path.exists(DB_ZIP):
    with zipfile.ZipFile(DB_ZIP) as z:
        z.extractall(os.path.dirname(DB))
OUT_DIR = os.path.join(BASE, "flutter-app", "assets")
ENC_OUT = os.path.join(OUT_DIR, "data.enc")
PUBLIC_DATA_DIR = os.path.join(BASE, "..", "bagzadeh-apk", "data")
PASSPHRASE = os.environ.get("BAGZADEH_PASSPHRASE", "BAGZADEH-BAANEH-1405-X9K2M7Q4")
ITERATIONS = 100000

from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

conn = sqlite3.connect(DB)
conn.row_factory = sqlite3.Row

persons = []
for r in conn.execute("SELECT * FROM persons"):
    persons.append({
        "id": r["id"],
        "name": r["full_name"] or "",
        "given": r["given_names"] or "",
        "sn": r["surname_now"] or "",
        "sab": r["surname_at_birth"] or "",
        "nick": r["nickname"] or "",
        "g": r["gender"] or "",
        "d": 1 if r["deceased"] == "Y" else 0,
        "f": r["father_id"] or "",
        "m": r["mother_id"] or "",
        "pid": r["partner_id"] or "",
        "pn": r["partner_name"] or "",
        "by": r["birth_year"] or "",
        "bp": r["birth_place"] or "",
        "bio": r["bio"] or "",
        "mob": r["mobile"] or "",
        "addr": r["address"] or "",
        "prof": r["profession"] or "",
        "sc": r["sub_clan_id"],
        "rd": r["root_distance"],
    })

clans = []
for r in conn.execute("SELECT * FROM sub_clans ORDER BY parent_id, id"):
    clans.append({
        "id": r["id"],
        "name": r["name"],
        "anchor": r["anchor_person_id"] or "",
        "parent": r["parent_id"],
        "desc": r["description"] or "",
        "council": r["council_user_id"],
    })

events = []
for r in conn.execute("SELECT * FROM events ORDER BY id"):
    events.append({
        "title": r["title"],
        "body": r["body"] or "",
        "date": r["event_date"] or "",
        "place": r["place"] or "",
    })

data = {"persons": persons, "clans": clans, "events": events}
raw = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
gz = gzip.compress(raw, compresslevel=9)

salt = os.urandom(16)
nonce = os.urandom(12)
kdf = PBKDF2HMAC(algorithm=hashes.SHA256(), length=32, salt=salt, iterations=ITERATIONS)
key = kdf.derive(PASSPHRASE.encode("utf-8"))
ct = AESGCM(key).encrypt(nonce, gz, None)
blob = salt + nonce + ct

os.makedirs(OUT_DIR, exist_ok=True)
with open(ENC_OUT, "wb") as f:
    f.write(blob)

os.makedirs(PUBLIC_DATA_DIR, exist_ok=True)
with open(os.path.join(PUBLIC_DATA_DIR, "data.enc"), "wb") as f:
    f.write(blob)

old_meta = {}
for version_file in (
    os.path.join(BASE, "bagzadeh-apk", "data", "version.json"),
    os.path.join(PUBLIC_DATA_DIR, "version.json"),
):
    if os.path.exists(version_file):
        with open(version_file, encoding="utf-8") as f:
            old_meta = json.load(f)
        break

version = int(os.environ.get("BAGZADEH_DATA_VERSION", "2026120802"))
fe_cfg = {
    "f": os.environ.get("FE_FAMILY_ID", "225422564547261484"),
    "p": os.environ.get("FE_PERSON_ID", "CPDD3"),
    "c": os.environ.get("FE_KEY", "34qzcj4iev1g881h"),
}
fe_clear = json.dumps(fe_cfg).encode("utf-8")
fe_salt = os.urandom(16)
fe_nonce = os.urandom(12)
fe_kdf = PBKDF2HMAC(algorithm=hashes.SHA256(), length=32, salt=fe_salt, iterations=ITERATIONS)
fe_key = fe_kdf.derive(PASSPHRASE.encode("utf-8"))
fe_ct = AESGCM(fe_key).encrypt(fe_nonce, fe_clear, None)
fe_blob = base64.b64encode(fe_salt + fe_nonce + fe_ct).decode("ascii")

meta = {
    "dataVersion": version,
    "count": len(persons),
    "sha256": hashlib.sha256(blob).hexdigest(),
    "serverUrl": old_meta.get("serverUrl", ""),
    "dataUrl": "https://raw.githubusercontent.com/rezaa2544/bagzadeh-apk/master/data/data.enc",
    "apkVersion": os.environ.get("BAGZADEH_APK_VERSION", old_meta.get("apkVersion", "1.5.0")),
    "apkUrl": "https://github.com/rezaa2544/bagzadeh-apk/releases/download/v1.0/bagzadeh-baneh.apk",
    "apkSha256": old_meta.get("apkSha256", ""),
    "apkPatches": old_meta.get("apkPatches", {}),
    "familyecho": fe_blob,
}
with open(os.path.join(PUBLIC_DATA_DIR, "version.json"), "w", encoding="utf-8") as f:
    json.dump(meta, f, ensure_ascii=False, indent=2)

print("persons:", len(persons), "| raw:", len(raw) // 1024, "KB | enc:", len(blob) // 1024, "KB")
print("version:", version, "| sha256:", meta["sha256"][:16])
conn.close()
if os.path.exists(DB) and os.path.exists(DB_ZIP):
    os.remove(DB)
