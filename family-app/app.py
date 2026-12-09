import os
import json
import secrets
import sqlite3
from functools import wraps

from flask import (Flask, g, request, session, redirect, url_for,
                   render_template, abort, jsonify, send_from_directory)
from werkzeug.security import generate_password_hash, check_password_hash
import segno

import db
import engine
import quiz as quizmod
import relations
import importer

app = Flask(__name__)
os.makedirs(db.DATA_DIR, exist_ok=True)
secret_file = os.path.join(db.DATA_DIR, "secret.key")
if not os.path.exists(secret_file):
    with open(secret_file, "w") as f:
        f.write(secrets.token_hex(32))
app.secret_key = open(secret_file).read().strip()

app.config["MAX_CONTENT_LENGTH"] = 30 * 1024 * 1024
INVITE_DAYS = 7
MAX_ATTEMPTS = 3


def get_conn():
    if "conn" not in g:
        g.conn = db.get_db()
    return g.conn


@app.teardown_appcontext
def close_conn(exc):
    conn = g.pop("conn", None)
    if conn is not None:
        conn.close()


def current_user():
    uid = session.get("uid")
    if not uid:
        return None
    return get_conn().execute("SELECT * FROM users WHERE id=? AND status='active'", (uid,)).fetchone()


def login_required(f):
    @wraps(f)
    def wrapper(*a, **kw):
        if not current_user():
            return redirect(url_for("login", next=request.path))
        return f(*a, **kw)
    return wrapper


def admin_required(f):
    @wraps(f)
    def wrapper(*a, **kw):
        u = current_user()
        if not u or u["role"] != "admin":
            abort(403)
        return f(*a, **kw)
    return wrapper


@app.after_request
def noindex(resp):
    resp.headers["X-Robots-Tag"] = "noindex, nofollow, noarchive"
    resp.headers["X-Frame-Options"] = "DENY"
    resp.headers["Referrer-Policy"] = "no-referrer"
    return resp


@app.route("/robots.txt")
def robots():
    return "User-agent: *\nDisallow: /\n", 200, {"Content-Type": "text/plain"}


def person_row(pid):
    return get_conn().execute("SELECT * FROM persons WHERE id=?", (pid,)).fetchone()


def can_view_contacts(user, person):
    if not user:
        return False
    if db.has_perm(user, "view_contacts"):
        if user["role"] == "admin":
            return True
        uid_sub = user_sub_clan(user)
        if uid_sub and person and person["sub_clan_id"] == uid_sub:
            return True
        if db.has_perm(user, "manage_members"):
            return uid_sub and person and person["sub_clan_id"] == uid_sub
    return False


def user_sub_clan(user):
    if user["person_id"]:
        p = person_row(user["person_id"])
        if p and p["sub_clan_id"]:
            return p["sub_clan_id"]
    return None


@app.route("/")
def home():
    u = current_user()
    if not u:
        return redirect(url_for("login"))
    conn = get_conn()
    card = None
    if u["person_id"]:
        card = relations.family_card(conn, u["person_id"])
    sub = None
    sc = user_sub_clan(u)
    if sc:
        sub = conn.execute("SELECT * FROM sub_clans WHERE id=?", (sc,)).fetchone()
    stats = {
        "persons": conn.execute("SELECT COUNT(*) c FROM persons").fetchone()["c"],
        "users": conn.execute("SELECT COUNT(*) c FROM users").fetchone()["c"],
        "clans": conn.execute("SELECT COUNT(*) c FROM sub_clans").fetchone()["c"],
    }
    events = conn.execute("SELECT * FROM events ORDER BY id DESC LIMIT 5").fetchall()
    return render_template("home.html", u=u, card=card, sub=sub, stats=stats, events=events)


@app.route("/login", methods=["GET", "POST"])
def login():
    err = None
    if request.method == "POST":
        username = (request.form.get("username") or "").strip()
        password = request.form.get("password") or ""
        user = get_conn().execute("SELECT * FROM users WHERE username=?", (username,)).fetchone()
        if user and user["status"] == "active" and check_password_hash(user["password_hash"], password):
            session["uid"] = user["id"]
            get_conn().execute("UPDATE users SET last_login=? WHERE id=?", (db.now(), user["id"]))
            get_conn().commit()
            nxt = request.args.get("next") or url_for("home")
            return redirect(nxt)
        err = "نام کاربری یا رمز عبور اشتباه است."
    return render_template("login.html", err=err)


@app.route("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))


def invite_context(token):
    conn = get_conn()
    inv = conn.execute("SELECT * FROM invite_codes WHERE token=?", (token,)).fetchone()
    if not inv:
        return None, "این لینک دعوت معتبر نیست."
    if inv["status"] == "cancelled":
        return None, "این دعوت‌نامه به دلیل تلاش‌های ناموفق لغو شده است. با مدیر طایفه تماس بگیرید."
    if inv["status"] == "used":
        return None, "این دعوت‌نامه قبلاً استفاده شده است."
    from datetime import datetime, timedelta
    created = datetime.fromisoformat(inv["created_at"])
    if datetime.utcnow() - created > timedelta(days=INVITE_DAYS):
        conn.execute("UPDATE invite_codes SET status='expired' WHERE token=?", (token,))
        conn.commit()
        return None, "مهلت این دعوت‌نامه تمام شده است."
    return inv, None


@app.route("/join/<token>", methods=["GET", "POST"])
def join(token):
    inv, err = invite_context(token)
    if err:
        return render_template("join.html", err=err, token=token, done=False)
    conn = get_conn()
    person = conn.execute("SELECT * FROM persons WHERE id=?", (inv["person_id"],)).fetchone()
    quiz = json.loads(inv["quiz"] or "[]")
    if not quiz:
        quiz = quizmod.build_quiz(conn, inv["person_id"])
        if len(quiz) < 4:
            return render_template("join.html", err="اطلاعات این فرد در شجره برای ساخت سؤال کافی نیست. با مدیر تماس بگیرید.", token=token, done=False)
        conn.execute("UPDATE invite_codes SET quiz=? WHERE token=?",
                     (json.dumps(quiz, ensure_ascii=False), token))
        conn.commit()

    if request.method == "POST":
        stage = request.form.get("stage") or "quiz"
        if stage == "register":
            ok, _ = quizmod.grade_quiz(quiz, json.loads(request.form.get("answers_json") or "{}"))
            if not ok:
                abort(400)
            username = (request.form.get("username") or "").strip()
            password = request.form.get("password") or ""
            if not username or len(password) < 6:
                return render_template("join.html", token=token, quiz=quiz, person=person,
                                       answers_json=request.form.get("answers_json"),
                                       err="نام کاربری و رمز (حداقل ۶ کاراکتر) را کامل کنید.", passed=True)
            exists = conn.execute("SELECT id FROM users WHERE username=?", (username,)).fetchone()
            if exists:
                return render_template("join.html", token=token, quiz=quiz, person=person,
                                       answers_json=request.form.get("answers_json"),
                                       err="این نام کاربری قبلاً گرفته شده است.", passed=True)
            cur = conn.execute(
                "INSERT INTO users (username, password_hash, person_id, role, perms, status, created_at) VALUES (?,?,?,?,?,?,?)",
                (username, generate_password_hash(password), inv["person_id"], "member", "[]", "active", db.now()),
            )
            conn.execute("UPDATE invite_codes SET status='used', used_by=?, used_at=? WHERE token=?",
                         (cur.lastrowid, db.now(), token))
            conn.commit()
            session["uid"] = cur.lastrowid
            return redirect(url_for("home"))

        answers = {}
        for i in range(len(quiz)):
            answers[str(i)] = request.form.get(f"a{i}") or ""
        ok, results = quizmod.grade_quiz(quiz, answers)
        if ok:
            return render_template("join.html", token=token, quiz=quiz, person=person,
                                   answers_json=json.dumps(answers, ensure_ascii=False),
                                   passed=True, results=results)
        attempts = inv["attempts"] + 1
        if attempts >= MAX_ATTEMPTS:
            conn.execute("UPDATE invite_codes SET attempts=?, status='cancelled' WHERE token=?",
                         (attempts, token))
            conn.commit()
            return render_template("join.html", err="متأسفانه ۳ پاسخ ناموفق ثبت شد و این دعوت‌نامه لغو شد. با مدیر طایفه تماس بگیرید.",
                                   token=token, done=False)
        conn.execute("UPDATE invite_codes SET attempts=? WHERE token=?", (attempts, token))
        conn.commit()
        return render_template("join.html", token=token, quiz=quiz, person=person,
                               err=f"پاسخ‌ها صحیح نبود. تلاش باقی‌مانده: {MAX_ATTEMPTS - attempts}",
                               results=results)

    return render_template("join.html", token=token, quiz=quiz, person=person)


@app.route("/search")
@login_required
def search():
    q = (request.args.get("q") or "").strip()
    conn = get_conn()
    results = []
    if q:
        nq = engine.norm(q)
        kq = engine.key_of(q)
        results = conn.execute(
            """SELECT * FROM persons WHERE name_norm LIKE ? OR name_key LIKE ?
               OR nickname LIKE ? OR surname_at_birth LIKE ? LIMIT 60""",
            (f"%{nq}%", f"%{kq}%", f"%{q}%", f"%{q}%"),
        ).fetchall()
    return render_template("search.html", q=q, results=results)


@app.route("/person/<pid>")
@login_required
def person(pid):
    conn = get_conn()
    card = relations.family_card(conn, pid)
    if not card:
        abort(404)
    u = current_user()
    show_contacts = can_view_contacts(u, card["person"])
    return render_template("person.html", card=card, u=u, show_contacts=show_contacts)


@app.route("/relation", methods=["GET", "POST"])
@login_required
def relation():
    conn = get_conn()
    result = None
    a = (request.form.get("a") or request.args.get("a") or "").strip()
    b = (request.form.get("b") or request.args.get("b") or "").strip()
    if a and b:
        pa = conn.execute("SELECT id, full_name FROM persons WHERE id=? OR full_name=? LIMIT 1", (a, a)).fetchone()
        pb = conn.execute("SELECT id, full_name FROM persons WHERE id=? OR full_name=? LIMIT 1", (b, b)).fetchone()
        if not pa:
            pa = conn.execute("SELECT id, full_name FROM persons WHERE name_norm LIKE ? LIMIT 1", (f"%{engine.norm(a)}%",)).fetchone()
        if not pb:
            pb = conn.execute("SELECT id, full_name FROM persons WHERE name_norm LIKE ? LIMIT 1", (f"%{engine.norm(b)}%",)).fetchone()
        if pa and pb:
            rel = relations.relationship(conn, pa["id"], pb["id"])
            result = {"a": pa, "b": pb, "rel": rel}
    return render_template("relation.html", result=result, a=a, b=b)


@app.route("/branches")
@login_required
def branches():
    conn = get_conn()
    tree = conn.execute("SELECT * FROM sub_clans ORDER BY parent_id, id").fetchall()
    counts = {}
    for r in conn.execute("SELECT sub_clan_id, COUNT(*) c FROM persons GROUP BY sub_clan_id"):
        counts[r["sub_clan_id"]] = r["c"]
    users_by_sub = {}
    for r in conn.execute("SELECT u.*, p.sub_clan_id sid FROM users u LEFT JOIN persons p ON p.id=u.person_id"):
        users_by_sub.setdefault(r["sid"], []).append(r)
    return render_template("branches.html", tree=tree, counts=counts, users_by_sub=users_by_sub)


@app.route("/card/<pid>")
@login_required
def card(pid):
    conn = get_conn()
    card = relations.family_card(conn, pid)
    if not card:
        abort(404)
    return render_template("card.html", card=card)


@app.route("/book")
@login_required
def book():
    conn = get_conn()
    clans = conn.execute("SELECT * FROM sub_clans ORDER BY parent_id, id").fetchall()
    heads = {}
    for sc in clans:
        if sc["anchor_person_id"]:
            heads[sc["id"]] = conn.execute("SELECT * FROM persons WHERE id=?",
                                          (sc["anchor_person_id"],)).fetchone()
    counts = {}
    for r in conn.execute("SELECT sub_clan_id, COUNT(*) c FROM persons GROUP BY sub_clan_id"):
        counts[r["sub_clan_id"]] = r["c"]
    return render_template("book.html", clans=clans, heads=heads, counts=counts)


@app.route("/events", methods=["GET", "POST"])
@login_required
def events():
    conn = get_conn()
    u = current_user()
    if request.method == "POST":
        if not db.has_perm(u, "manage_members") and u["role"] != "admin":
            abort(403)
        conn.execute("INSERT INTO events (title, body, event_date, place, created_by, created_at) VALUES (?,?,?,?,?,?)",
                     ((request.form.get("title") or "").strip(),
                      (request.form.get("body") or "").strip(),
                      (request.form.get("event_date") or "").strip(),
                      (request.form.get("place") or "").strip(),
                      u["id"], db.now()))
        conn.commit()
        return redirect(url_for("events"))
    evs = conn.execute("SELECT e.*, u.username FROM events e LEFT JOIN users u ON u.id=e.created_by ORDER BY e.id DESC").fetchall()
    return render_template("events.html", events=evs, u=u)


def visible_channels(u):
    conn = get_conn()
    chans = []
    if db.has_perm(u, "chat_global"):
        chans.extend(conn.execute("SELECT * FROM channels WHERE kind='global'").fetchall())
    if u["role"] == "admin":
        chans.extend(conn.execute("SELECT * FROM channels WHERE kind='admin'").fetchall())
        chans.extend(conn.execute("SELECT * FROM channels WHERE kind='subclan'").fetchall())
    else:
        sc = user_sub_clan(u)
        if sc and db.has_perm(u, "chat_subclan"):
            chans.extend(conn.execute("SELECT * FROM channels WHERE sub_clan_id=?", (sc,)).fetchall())
    return chans


@app.route("/chat/")
@app.route("/chat/<key>")
@login_required
def chat(key=None):
    u = current_user()
    chans = visible_channels(u)
    if not chans:
        abort(403)
    active = None
    if key:
        for c in chans:
            if c["key"] == key:
                active = c
                break
    if active is None:
        active = chans[0]
    msgs = get_conn().execute(
        "SELECT m.*, u.username FROM messages m JOIN users u ON u.id=m.user_id WHERE m.channel_id=? AND m.deleted=0 ORDER BY m.id DESC LIMIT 60",
        (active["id"],),
    ).fetchall()
    return render_template("chat.html", chans=chans, active=active, msgs=list(reversed(msgs)), u=u)


@app.route("/api/chat/<key>")
@login_required
def api_chat(key):
    u = current_user()
    conn = get_conn()
    chans = {c["key"]: c for c in visible_channels(u)}
    if key not in chans:
        abort(403)
    after = int(request.args.get("after") or 0)
    rows = conn.execute(
        "SELECT m.id, m.body, m.created_at, u.username FROM messages m JOIN users u ON u.id=m.user_id WHERE m.channel_id=? AND m.deleted=0 AND m.id>? ORDER BY m.id LIMIT 100",
        (chans[key]["id"], after),
    ).fetchall()
    return jsonify([dict(r) for r in rows])


@app.route("/api/chat/<key>", methods=["POST"])
@login_required
def api_chat_post(key):
    u = current_user()
    conn = get_conn()
    chans = {c["key"]: c for c in visible_channels(u)}
    if key not in chans:
        abort(403)
    body = (request.json.get("body") or "").strip() if request.is_json else ""
    if not body:
        return jsonify({"error": "empty"}), 400
    conn.execute("INSERT INTO messages (channel_id, user_id, body, created_at) VALUES (?,?,?,?)",
                 (chans[key]["id"], u["id"], body[:2000], db.now()))
    conn.commit()
    return jsonify({"ok": True})


@app.route("/api/persons")
@login_required
def api_persons():
    q = (request.args.get("q") or "").strip()
    conn = get_conn()
    if not q:
        return jsonify([])
    nq = engine.norm(q)
    rows = conn.execute(
        "SELECT id, full_name, surname_at_birth, gender FROM persons WHERE name_norm LIKE ? OR name_key LIKE ? LIMIT 15",
        (f"%{nq}%", f"%{engine.key_of(q)}%"),
    ).fetchall()
    return jsonify([dict(r) for r in rows])


@app.route("/admin", methods=["GET", "POST"])
@login_required
def admin():
    u = current_user()
    conn = get_conn()
    if request.method == "POST":
        action = request.form.get("action")
        if action == "invite" and db.has_perm(u, "create_invites"):
            pid = (request.form.get("person_id") or "").strip()
            p = conn.execute("SELECT id FROM persons WHERE id=? OR full_name=? LIMIT 1", (pid, pid)).fetchone()
            if not p:
                p = conn.execute("SELECT id FROM persons WHERE name_norm LIKE ? LIMIT 1", (f"%{engine.norm(pid)}%",)).fetchone()
            if p:
                token = secrets.token_urlsafe(16)
                quiz = quizmod.build_quiz(conn, p["id"])
                from datetime import datetime, timedelta
                expires = (datetime.utcnow() + timedelta(days=INVITE_DAYS)).isoformat(timespec="seconds")
                conn.execute(
                    "INSERT INTO invite_codes (token, person_id, created_by, created_at, expires_at, quiz, status) VALUES (?,?,?,?,?,?,?)",
                    (token, p["id"], u["id"], db.now(), expires,
                     json.dumps(quiz, ensure_ascii=False), "pending"),
                )
                conn.commit()
                link = url_for("join", token=token, _external=True)
                qr = segno.make(link, error="m")
                qr_uri = qr.svg_data_uri(scale=5)
                session["last_invite"] = {"link": link, "qr": qr_uri, "person": p["id"], "nquiz": len(quiz)}
        elif action == "set_role" and db.has_perm(u, "manage_roles"):
            uid = int(request.form.get("user_id"))
            role = request.form.get("role")
            if role in db.ROLE_PERMS:
                conn.execute("UPDATE users SET role=? WHERE id=?", (role, uid))
                conn.commit()
        elif action == "set_perms" and db.has_perm(u, "manage_roles"):
            uid = int(request.form.get("user_id"))
            perms = request.form.getlist("perm")
            conn.execute("UPDATE users SET perms=? WHERE id=?",
                         (json.dumps([p for p in perms if p in db.PERMS]), uid))
            conn.commit()
        elif action == "set_status" and db.has_perm(u, "manage_members"):
            uid = int(request.form.get("user_id"))
            st = request.form.get("status")
            if st in ("active", "suspended"):
                conn.execute("UPDATE users SET status=? WHERE id=?", (st, uid))
                conn.commit()
        elif action == "subclan" and u["role"] == "admin":
            name = (request.form.get("name") or "").strip()
            anchor = (request.form.get("anchor") or "").strip()
            parent_id = request.form.get("parent_id") or None
            desc = (request.form.get("description") or "").strip()
            if name:
                conn.execute("INSERT INTO sub_clans (name, anchor_person_id, parent_id, description) VALUES (?,?,?,?)",
                             (name, anchor or None, int(parent_id) if parent_id else None, desc))
                conn.commit()
                importer.compute_sub_clans_and_distances(conn)
                conn.execute("INSERT OR IGNORE INTO channels (key, name, sub_clan_id, kind) VALUES (?,?,?,?)",
                             ("clan_" + str(conn.execute("SELECT MAX(id) FROM sub_clans").fetchone()[0]),
                              "گفتگوی " + name,
                              conn.execute("SELECT MAX(id) FROM sub_clans").fetchone()[0], "subclan"))
                conn.commit()
        elif action == "council" and u["role"] == "admin":
            sc_id = int(request.form.get("sub_clan_id"))
            council_uid = request.form.get("council_user_id")
            conn.execute("UPDATE sub_clans SET council_user_id=? WHERE id=?",
                         (int(council_uid) if council_uid else None, sc_id))
            if council_uid:
                conn.execute("UPDATE users SET role='council' WHERE id=? AND role='member'",
                             (int(council_uid),))
            conn.commit()
        elif action == "import" and db.has_perm(u, "import_data"):
            f = request.files.get("file")
            if f and f.filename.endswith(".csv"):
                tmp = os.path.join(db.DATA_DIR, "upload.csv")
                f.save(tmp)
                rows = importer.load_csv(tmp)
                report = importer.import_rows(conn, rows, batch_id=f.filename)
                importer.compute_sub_clans_and_distances(conn)
                session["import_report"] = report
        return redirect(url_for("admin"))

    users = conn.execute("SELECT u.*, p.full_name FROM users u LEFT JOIN persons p ON p.id=u.person_id ORDER BY u.id").fetchall()
    invites = conn.execute("SELECT i.*, p.full_name FROM invite_codes i LEFT JOIN persons p ON p.id=i.person_id ORDER BY i.created_at DESC LIMIT 50").fetchall()
    clans = conn.execute("SELECT s.*, u.username council_name FROM sub_clans s LEFT JOIN users u ON u.id=s.council_user_id ORDER BY s.parent_id, s.id").fetchall()
    logs = conn.execute("SELECT * FROM change_log ORDER BY id DESC LIMIT 50").fetchall()
    batches = conn.execute("SELECT * FROM import_batches ORDER BY id DESC LIMIT 10").fetchall()
    last_invite = session.pop("last_invite", None)
    import_report = session.pop("import_report", None)
    return render_template("admin.html", u=u, users=users, invites=invites, clans=clans,
                           logs=logs, batches=batches, last_invite=last_invite,
                           import_report=import_report, perms=db.PERMS)


@app.route("/admin/user/<int:uid>", methods=["GET", "POST"])
@login_required
def admin_user(uid):
    u = current_user()
    if u["role"] != "admin" and not db.has_perm(u, "manage_roles"):
        abort(403)
    conn = get_conn()
    target = conn.execute("SELECT * FROM users WHERE id=?", (uid,)).fetchone()
    if not target:
        abort(404)
    if request.method == "POST":
        role = request.form.get("role")
        if role in db.ROLE_PERMS:
            conn.execute("UPDATE users SET role=? WHERE id=?", (role, uid))
        perms = request.form.getlist("perm")
        conn.execute("UPDATE users SET perms=? WHERE id=?",
                     (json.dumps([p for p in perms if p in db.PERMS]), uid))
        conn.commit()
        return redirect(url_for("admin_user", uid=uid))
    return render_template("admin_user.html", u=u, target=target, perms=db.PERMS)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000, debug=False)
