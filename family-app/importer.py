import csv
import json
import re
import os
from collections import defaultdict, deque

import db
import engine

GENDER_HINTS_MALE = re.compile(r"(بگ|خان$|آغا|آقا|سلطان|میرزا|شیخ)")
GENDER_HINTS_FEMALE = re.compile(r"(خانم|بیگم|بانو)")


def _person_gender(conn_cache, pid):
    r = conn_cache.get(pid)
    return (r["gender"] if r else "") or ""


def detect_swaps(rows):
    by_id = {r["ID"]: r for r in rows}
    fixes = []
    for r in rows:
        mi = (r.get("Mother ID") or "").strip()
        fi = (r.get("Father ID") or "").strip()
        mg = (by_id.get(mi, {}).get("Gender", "") if mi else "")
        fg = (by_id.get(fi, {}).get("Gender", "") if fi else "")
        kind = None
        if mi and fi and mg == "Male" and fg == "Female":
            kind = "swap_both"
        elif mi and not fi and mg == "Male":
            kind = "move_father"
        elif fi and not mi and fg == "Female":
            kind = "move_mother"
        else:
            mname = (r.get("Mother name") or "").strip()
            fname = (r.get("Father name") or "").strip()
            if mname and fname:
                m_male = bool(GENDER_HINTS_MALE.search(mname)) and not GENDER_HINTS_FEMALE.search(mname)
                f_female = bool(GENDER_HINTS_FEMALE.search(fname))
                if m_male and f_female:
                    kind = "swap_both_names"
        if kind:
            fixes.append((r["ID"], kind))
    return fixes


def apply_fixes(rows):
    fixes = detect_swaps(rows)
    by_id = {r["ID"]: r for r in rows}
    for pid, kind in fixes:
        r = by_id[pid]
        if kind == "swap_both" or kind == "swap_both_names":
            r["Mother ID"], r["Father ID"] = r["Father ID"], r["Mother ID"]
            r["Mother name"], r["Father name"] = r["Father name"], r["Mother name"]
        elif kind == "move_father":
            r["Father ID"], r["Father name"] = r["Mother ID"], r["Mother name"]
            r["Mother ID"], r["Mother name"] = "", ""
        elif kind == "move_mother":
            r["Mother ID"], r["Mother name"] = r["Father ID"], r["Father name"]
            r["Father ID"], r["Father name"] = "", ""
    return fixes


def load_csv(path):
    with open(path, encoding="utf-8-sig", newline="") as f:
        rows = list(csv.DictReader(f))
    return rows


TRACKED = [
    "Full name", "Given names now", "Surname now", "Surname at birth", "Nickname",
    "Gender", "Deceased", "Father ID", "Mother ID", "Partner ID", "Partner name",
    "Birth year", "Birth place", "Death place", "Bio notes", "Mobile", "Email",
    "Address", "Profession",
]


def row_fields(r):
    return {k: (r.get(k) or "").strip() for k in TRACKED}


def import_rows(conn, rows, batch_id=None):
    fixes = apply_fixes(rows)
    existing = {x["id"]: x for x in conn.execute("SELECT * FROM persons")}
    added, updated, removed = [], [], []
    fix_set = {pid for pid, _ in fixes}

    for r in rows:
        pid = (r.get("ID") or "").strip()
        if not pid:
            continue
        name = (r.get("Full name") or "").strip()
        aliases = engine.extract_aliases(name)
        nick = (r.get("Nickname") or "").strip()
        if nick and nick not in aliases:
            aliases.append(nick)
        vals = {
            "full_name": name,
            "given_names": (r.get("Given names now") or "").strip(),
            "surname_now": (r.get("Surname now") or "").strip(),
            "surname_at_birth": (r.get("Surname at birth") or "").strip(),
            "nickname": nick,
            "gender": (r.get("Gender") or "").strip(),
            "deceased": (r.get("Deceased") or "").strip(),
            "father_id": (r.get("Father ID") or "").strip(),
            "mother_id": (r.get("Mother ID") or "").strip(),
            "partner_id": (r.get("Partner ID") or "").strip(),
            "partner_name": (r.get("Partner name") or "").strip(),
            "birth_year": (r.get("Birth year") or "").strip(),
            "birth_place": (r.get("Birth place") or "").strip(),
            "death_place": (r.get("Death place") or "").strip(),
            "bio": (r.get("Bio notes") or "").strip(),
            "mobile": (r.get("Mobile") or "").strip(),
            "email": (r.get("Email") or "").strip(),
            "address": (r.get("Address") or "").strip(),
            "profession": (r.get("Profession") or "").strip(),
            "name_norm": engine.norm(name),
            "name_key": engine.key_of(name),
            "aliases": json.dumps(aliases, ensure_ascii=False),
            "swap_fixed": 1 if pid in fix_set else 0,
        }
        if pid not in existing:
            added.append(pid)
            conn.execute(
                f"INSERT INTO persons (id, {', '.join(vals)}) VALUES ({', '.join(['?'] * (len(vals) + 1))})",
                [pid] + list(vals.values()),
            )
        else:
            old = existing[pid]
            changed = any(
                (old[k] or "") != v for k, v in vals.items() if k != "swap_fixed"
            )
            if changed or pid in fix_set:
                updated.append(pid)
                conn.execute(
                    f"UPDATE persons SET {', '.join(f'{k}=?' for k in vals)} WHERE id=?",
                    list(vals.values()) + [pid],
                )

    current_ids = {((r.get("ID") or "").strip()) for r in rows}
    for pid in existing:
        if pid not in current_ids:
            removed.append(pid)

    conn.execute(
        "INSERT INTO import_batches (filename, imported_at, stats) VALUES (?,?,?)",
        (os.path.basename(str(batch_id or "upload")), db.now(), json.dumps({
            "added": len(added), "updated": len(updated),
            "removed": len(removed), "swap_fixed": len(fixes),
        }, ensure_ascii=False)),
    )
    bid = conn.execute("SELECT last_insert_rowid()").fetchone()[0]
    for pid, kind in fixes:
        conn.execute(
            "INSERT INTO change_log (batch_id, kind, person_id, detail, created_at) VALUES (?,?,?,?,?)",
            (bid, "swap_fixed", pid, kind, db.now()),
        )
    for pid in added[:2000]:
        conn.execute(
            "INSERT INTO change_log (batch_id, kind, person_id, detail, created_at) VALUES (?,?,?,?,?)",
            (bid, "added", pid, "", db.now()),
        )
    conn.commit()
    return {
        "added": len(added), "updated": len(updated),
        "removed": len(removed), "swap_fixed": len(fixes),
        "fixes": fixes[:200], "batch_id": bid,
    }


def build_children_index(conn):
    children = defaultdict(list)
    for r in conn.execute("SELECT id, father_id, mother_id FROM persons"):
        if r["father_id"]:
            children[r["father_id"]].append(r["id"])
        if r["mother_id"]:
            children[r["mother_id"]].append(r["id"])
    return children


def compute_sub_clans_and_distances(conn):
    anchors = {}
    for sc in conn.execute("SELECT id, anchor_person_id FROM sub_clans"):
        if sc["anchor_person_id"]:
            anchors[sc["anchor_person_id"]] = sc["id"]
    parent = {}
    father = {}
    for r in conn.execute("SELECT id, father_id, mother_id FROM persons"):
        parent[r["id"]] = [p for p in (r["father_id"], r["mother_id"]) if p]
        if r["father_id"]:
            father[r["id"]] = r["father_id"]
    sub_of = {}
    dist = {}
    for pid in parent:
        # زیر-شاخه: از هر دو خط پدر و مادر
        q = deque([(pid, 0)])
        seen = {pid}
        found_sub = None
        while q:
            cur, d = q.popleft()
            if cur in anchors:
                found_sub = anchors[cur]
                break
            if d > 40:
                continue
            for p in parent.get(cur, []):
                if p not in seen:
                    seen.add(p)
                    q.append((p, d + 1))
        sub_of[pid] = found_sub
        # نسل تا ریشه (ورود به برنامه): فقط خط پدری
        q = deque([(pid, 0)])
        seen = {pid}
        found_root = None
        while q:
            cur, d = q.popleft()
            if cur == "START":
                found_root = d
                break
            if d > 40:
                continue
            f = father.get(cur)
            if f and f not in seen:
                seen.add(f)
                q.append((f, d + 1))
        dist[pid] = found_root
    for pid, sc in sub_of.items():
        conn.execute("UPDATE persons SET sub_clan_id=? WHERE id=?", (sc, pid))
    for pid, d in dist.items():
        conn.execute("UPDATE persons SET root_distance=? WHERE id=?", (d, pid))
    conn.commit()
    return sub_of, dist
