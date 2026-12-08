import re
import unicodedata

DIAC = re.compile(r"[\u064B-\u065F\u0670\u0640]")
AR2FA = str.maketrans({
    "ي": "ی", "ى": "ی", "ك": "ک", "ة": "ه", "ؤ": "و",
    "إ": "ا", "أ": "ا", "ٱ": "ا", "آ": "ا", "ئ": "ی", "ﻻ": "لا",
})
QUOTED = re.compile(r"[\"'«»]([^\"'«»]{2,40})[\"'«»]")
TITLES = {
    "حاج", "حاجی", "حاجیه", "مام", "ماما", "وستا", "میر", "میرزا",
    "خان", "خانم", "بیگم", "بگ", "آغا", "آقا", "شیخ", "ملا", "مولانا",
    "سید", "سیده", "بابا", "دکتر", "مهندس", "استاد", "شازاده", "سردار",
    "سرهنگ", "ستوان", "استوار", "گروهبان", "سرباز", "نایب", "والی",
}


def norm(s):
    if not s:
        return ""
    s = unicodedata.normalize("NFKC", str(s))
    s = s.translate(AR2FA)
    s = DIAC.sub("", s)
    s = s.replace("\u200c", "").replace("\u200e", "").replace("\u200f", "")
    s = re.sub(r"[()\[\]{}،,._\-*/\\|~+=<>@#$%^&!?;:]", " ", s)
    s = re.sub(r"\s+", " ", s).strip().lower()
    return s


def tokens(s):
    return [t for t in norm(s).split() if t]


def stripped_tokens(s):
    return [t for t in tokens(s) if t not in TITLES and len(t) >= 2]


def key_of(s):
    return norm(s).replace(" ", "")


def extract_aliases(name):
    return [q.strip() for q in QUOTED.findall(name or "") if q.strip()]


def candidate_variants(name):
    out = []
    for base in (name,):
        if base:
            out.append(base)
    for alias in extract_aliases(name):
        out.append(alias)
    toks = stripped_tokens(name)
    if len(toks) >= 3:
        out.append(" ".join(toks[:2]))
        out.append(" ".join(toks[-2:]))
    return [v for v in out if v]


def _score(answer, expected):
    a_full = norm(answer)
    e_full = norm(expected)
    if not a_full or not e_full:
        return 0.0
    if a_full == e_full:
        return 1.0
    if key_of(answer) == key_of(expected):
        return 1.0
    a_toks = stripped_tokens(answer)
    e_toks = stripped_tokens(expected)
    if not a_toks or not e_toks:
        return 0.0
    joined_a = "".join(a_toks)
    if len(joined_a) < 3:
        return 0.0
    if sorted(a_toks) == sorted(e_toks):
        return 1.0
    if all(t in e_toks for t in a_toks):
        return 0.95
    e_key = "".join(e_toks)
    if len(joined_a) >= 4 and joined_a in e_key:
        return 0.9
    inter = len(set(a_toks) & set(e_toks))
    union = len(set(a_toks) | set(e_toks))
    if inter and inter / union >= 0.6 and inter >= max(len(a_toks), len(e_toks)) - 1:
        return 0.8
    if len(a_toks) == 1 and len(e_toks) == 1:
        if a_toks[0].startswith(e_toks[0][:4]) and abs(len(a_toks[0]) - len(e_toks[0])) <= 2:
            return 0.75
        if e_toks[0].startswith(a_toks[0][:4]) and abs(len(a_toks[0]) - len(e_toks[0])) <= 2:
            return 0.75
    return 0.0


def match_answer(answer, candidates, threshold=0.75):
    best = 0.0
    for cand in candidates:
        s = _score(answer, cand)
        if s > best:
            best = s
        if best >= 1.0:
            return True, 1.0
    return best >= threshold, best


def candidates_for_person(row):
    cands = []
    for field in ("full_name", "given_names", "nickname"):
        v = (row[field] if isinstance(row, dict) else row[field] if row[field] else "") or ""
        if v:
            cands.append(v)
    for v in candidate_variants(row["full_name"] if isinstance(row, dict) else row["full_name"]):
        if v not in cands:
            cands.append(v)
    try:
        aliases = json_loads(row["aliases"])
        for a in aliases:
            if a not in cands:
                cands.append(a)
    except Exception:
        pass
    return cands


def json_loads(s):
    import json
    return json.loads(s or "[]")
