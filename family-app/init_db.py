import os
import json
import secrets
import sys

import db
import importer
import quiz as quizmod

BASE = os.path.dirname(os.path.abspath(__file__))
CSV_PATH = os.path.join(BASE, "..", "uploads", "Family-Echo-8-Dec-2026-114859563.csv")

SUB_CLANS = [
    ("طایفه‌ی میر محمد خان", "START", None, "ریشه‌ی اصلی طایفه"),
    ("سلیمان بگ کنده سوره", "DTLAJ", 1, "فرزندان سلیمان بگ — ۱۲ شاخه"),
    ("احمد بگ", "MUG2Y", 2, ""),
    ("جمشید بگ", "EIVVN", 2, ""),
    ("عبده بگ", "JIQOH", 2, ""),
    ("محمد بگ", "Q0W5R", 2, ""),
    ("عبدالله بگ بلکه", "DFKUD", 2, ""),
    ("حاج علی بگ بیاندره", "ER4AB", 2, ""),
    ("عثمان بگ سیرانبند", "RMZFA", 2, ""),
    ("بهرام بگ شیوه گویزان", "LK8CM", 2, ""),
    ("حسین بگ چمپاراو", "O4E9S", 2, ""),
    ("وسو بگ کانی سیف", "HVZ2M", 2, ""),
    ("حسن بگ کنده سوره", "VJ564", 2, ""),
    ("بیرم بگ گرماو", "DHIP6", 2, ""),
    ("دارینه", "GFDN6", 10, "زیرشاخه‌ی نمونه: نسل آغال بگ دارینه"),
]


def main():
    os.makedirs(db.DATA_DIR, exist_ok=True)
    conn = db.get_db()
    db.init_schema(conn)

    print("loading csv ...")
    rows = importer.load_csv(CSV_PATH)
    print("importing", len(rows), "rows ...")
    report = importer.import_rows(conn, rows, batch_id=os.path.basename(CSV_PATH))
    print("import report:", json.dumps(report, ensure_ascii=False))

    for name, anchor, parent_idx, desc in SUB_CLANS:
        exists = conn.execute("SELECT id FROM sub_clans WHERE name=?", (name,)).fetchone()
        if exists:
            continue
        parent_id = None
        if parent_idx is not None:
            parent_id = parent_idx + 1
        conn.execute(
            "INSERT INTO sub_clans (name, anchor_person_id, parent_id, description) VALUES (?,?,?,?)",
            (name, anchor, parent_id, desc),
        )
    conn.commit()

    print("computing sub-clans and distances ...")
    importer.compute_sub_clans_and_distances(conn)

    for sc in conn.execute("SELECT id, name FROM sub_clans"):
        conn.execute(
            "INSERT OR IGNORE INTO channels (key, name, sub_clan_id, kind) VALUES (?,?,?,?)",
            ("clan_%d" % sc["id"], "گفتگوی " + sc["name"], sc["id"], "subclan"),
        )
    conn.execute("INSERT OR IGNORE INTO channels (key, name, sub_clan_id, kind) VALUES ('global','گفتگوی عمومی طایفه',NULL,'global')")
    conn.execute("INSERT OR IGNORE INTO channels (key, name, sub_clan_id, kind) VALUES ('admin','اتاق مدیران',NULL,'admin')")
    conn.commit()

    from werkzeug.security import generate_password_hash
    admin_exists = conn.execute("SELECT id FROM users WHERE username='reza'").fetchone()
    if not admin_exists:
        conn.execute(
            "INSERT INTO users (username, password_hash, person_id, role, perms, status, created_at) VALUES (?,?,?,?,?,?,?)",
            ("reza", generate_password_hash("MirKhan#1405"), "I9I3B", "admin", "[]", "active", db.now()),
        )
        conn.commit()
    admin = conn.execute("SELECT * FROM users WHERE username='reza'").fetchone()
    conn.execute(
        "INSERT INTO messages (channel_id, user_id, body, created_at) SELECT id, ?, ?, ? FROM channels WHERE key='global'",
        (admin["id"], "به شبکه‌ی خانواده‌ی بگ‌زاده‌های بانه خوش آمدید. اینجا خانه‌ی مشترک ماست.", db.now()),
    )
    conn.commit()

    demo_invite = conn.execute("SELECT token FROM invite_codes WHERE person_id='I9I3B'").fetchone()
    if not demo_invite:
        token = secrets.token_urlsafe(16)
        quiz = quizmod.build_quiz(conn, "I9I3B")
        conn.execute(
            "INSERT INTO invite_codes (token, person_id, created_by, created_at, expires_at, quiz, status) VALUES (?,?,?,?,?,?,?)",
            (token, "I9I3B", admin["id"], db.now(), db.now(),
             json.dumps(quiz, ensure_ascii=False), "pending"),
        )
        conn.commit()
        print("DEMO INVITE for رضا احمدی (I9I3B):")
        print("http://localhost:8000/join/" + token)
        print("quiz questions:", len(quiz))

    n_persons = conn.execute("SELECT COUNT(*) c FROM persons").fetchone()["c"]
    n_swapped = conn.execute("SELECT COUNT(*) c FROM persons WHERE swap_fixed=1").fetchone()["c"]
    n_sub = conn.execute("SELECT COUNT(*) c FROM persons WHERE sub_clan_id IS NOT NULL").fetchone()["c"]
    print("persons:", n_persons, "| swap-fixed:", n_swapped, "| with sub-clan:", n_sub)
    conn.close()


if __name__ == "__main__":
    main()
