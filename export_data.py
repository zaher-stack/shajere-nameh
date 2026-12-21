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
# رمز از متغیر محیطی یا فایل محلی export_data.env (هر دو خارج از گیت)
_env_file = os.path.join(BASE, "export_data.env")
if os.path.exists(_env_file):
    with open(_env_file, encoding="utf-8") as _ef:
        for _line in _ef:
            _line = _line.strip()
            if _line and not _line.startswith("#") and "=" in _line:
                _k, _v = _line.split("=", 1)
                os.environ.setdefault(_k.strip(), _v.strip())
PASSPHRASE = os.environ.get("BAGZADEH_PASSPHRASE", "")
if not PASSPHRASE:
    raise SystemExit("BAGZADEH_PASSPHRASE is not set (put it in export_data.env)")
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

# طبق درخواست کارفرما: «دارینه» (روستا/زیرشاخهٔ نسل آغال بگ) شاخه محسوب
# نمی‌شود و نباید در آمار یا صفحهٔ شاخه‌ها بیاید. (وسو بگ — پسر سلیمان بگ —
# خودش شاخه است و حذف نمی‌شود؛ درخواست صریح کارفرما.)
# حذف از همین‌جا انجام می‌شود تا با هر بازتولید داده پایدار بماند.
NON_BRANCH_NAMES = {"دارینه"}
_removed = {r["id"]: r["parent_id"] for r in conn.execute(
    "SELECT id, parent_id FROM sub_clans WHERE name IN ('دارینه')"
)}

clans = []
for r in conn.execute("SELECT * FROM sub_clans ORDER BY parent_id, id"):
    if r["name"] in NON_BRANCH_NAMES:
        continue
    clans.append({
        "id": r["id"],
        "name": r["name"],
        "anchor": r["anchor_person_id"] or "",
        "parent": r["parent_id"],
        "desc": r["description"] or "",
        "council": r["council_user_id"],
    })
# اعضای شاخه‌های حذف‌شده به پدرِ آن شاخه منتقل می‌شوند تا شمارش‌ها
# زیر شاخهٔ زندهٔ بالادستی حساب شود.
for p in persons:
    if p["sc"] in _removed:
        p["sc"] = _removed[p["sc"]]
print("clans (branches):", len(clans), [c["name"] for c in clans])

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

# ادغام ایمن: فقط فیلدهای داده به‌روز می‌شوند؛ فیلدهای APK (apkVersion, apkHashes,
# apkPatches, apkChangelog, apkUrl و ...) دست‌نخورده از نسخهٔ قبلی می‌مانند.
version = int(
    os.environ.get("BAGZADEH_DATA_VERSION")
    or old_meta.get("dataVersion")
    or 2026120802
)
fe_cfg = {
    "f": os.environ["FE_FAMILY_ID"],
    "p": os.environ["FE_PERSON_ID"],
    "c": os.environ["FE_KEY"],
}
fe_clear = json.dumps(fe_cfg).encode("utf-8")
fe_salt = os.urandom(16)
fe_nonce = os.urandom(12)
fe_kdf = PBKDF2HMAC(algorithm=hashes.SHA256(), length=32, salt=fe_salt, iterations=ITERATIONS)
fe_key = fe_kdf.derive(PASSPHRASE.encode("utf-8"))
fe_ct = AESGCM(fe_key).encrypt(fe_nonce, fe_clear, None)
fe_blob = base64.b64encode(fe_salt + fe_nonce + fe_ct).decode("ascii")

meta = dict(old_meta)
meta.update({
    "dataVersion": version,
    "count": len(persons),
    "sha256": hashlib.sha256(blob).hexdigest(),
    "dataUrl": "https://raw.githubusercontent.com/zaher-stack/bagzadeh-apk/master/data/data.enc",
    "familyecho": fe_blob,
})
with open(os.path.join(PUBLIC_DATA_DIR, "version.json"), "w", encoding="utf-8") as f:
    json.dump(meta, f, ensure_ascii=False, indent=2)
print("version.json merged:", {k: meta.get(k) for k in ("dataVersion", "count", "apkVersion")})
