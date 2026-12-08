import json
import db
import engine


def _row(conn, pid):
    return conn.execute("SELECT * FROM persons WHERE id=?", (pid,)).fetchone()


def _good_name(r):
    if not r:
        return None
    n = (r["full_name"] or "").strip()
    if not n or n.startswith("؟") or n.startswith("?") or re_match_x(n):
        return None
    return r


def re_match_x(n):
    import re
    return bool(re.match(r"^x+\s", n, re.I)) or n.isdigit()


def _candidates_for(row):
    return engine.candidates_for_person(row)


def _children(conn, pid):
    out = []
    for key in ("father_id", "mother_id"):
        for r in conn.execute(f"SELECT * FROM persons WHERE {key}=?", (pid,)):
            g = _good_name(r)
            if g:
                out.append(g)
    return out


def _siblings(conn, pid):
    r = _row(conn, pid)
    if not r:
        return []
    out = []
    for parent_id in (r["father_id"], r["mother_id"]):
        if parent_id:
            for s in _children(conn, parent_id):
                if s["id"] != pid and s["id"] not in [x["id"] for x in out]:
                    out.append(s)
    return out


def build_quiz(conn, person_id, n_easy=2, n_hard=2):
    p = _row(conn, person_id)
    if not p:
        return []
    facts = []

    def add(question, row_or_name, difficulty):
        if isinstance(row_or_name, str):
            cands = [row_or_name]
        else:
            if not _good_name(row_or_name):
                return
            cands = _candidates_for(row_or_name)
        if cands:
            facts.append({
                "q": question,
                "accepted": cands,
                "difficulty": difficulty,
            })

    father = _row(conn, p["father_id"]) if p["father_id"] else None
    mother = _row(conn, p["mother_id"]) if p["mother_id"] else None
    if father:
        add("نام پدر شما چیست؟", father, "easy")
    if mother:
        add("نام مادر شما چیست؟", mother, "easy")
    if father and father["father_id"]:
        gf = _row(conn, father["father_id"])
        if gf:
            add("نام پدربزرگ پدری شما چیست؟", gf, "hard")
    if father:
        uncles = [s for s in _siblings(conn, father["id"]) if s["gender"] == "Male"]
        names = []
        for u in uncles:
            for c in _candidates_for(u):
                if c not in names:
                    names.append(c)
        if names:
            facts.append({
                "q": "نام یکی از عموهای خود را بنویسید.",
                "accepted": names,
                "difficulty": "hard",
            })
    if p["surname_at_birth"]:
        add("نام روستا یا محله‌ی اصلی خانواده‌ی پدری شما (نام خانوادگی در زمان تولد) چیست؟",
            p["surname_at_birth"], "hard")
    if p["partner_name"]:
        add("نام همسر شما چیست؟", p["partner_name"], "easy")
    kids = _children(conn, person_id)
    knames = []
    for k in kids:
        for c in _candidates_for(k):
            if c not in knames:
                knames.append(c)
    if knames:
        facts.append({
            "q": "نام یکی از فرزندان خود را بنویسید.",
            "accepted": knames,
            "difficulty": "easy",
        })
    sibs = _siblings(conn, person_id)
    snames = []
    for s in sibs:
        for c in _candidates_for(s):
            if c not in snames:
                snames.append(c)
    if snames:
        facts.append({
            "q": "نام یکی از برادران یا خواهران خود را بنویسید.",
            "accepted": snames,
            "difficulty": "easy",
        })
    if p["birth_place"]:
        add("محل تولد شما کجاست؟", p["birth_place"], "hard")

    easy = [f for f in facts if f["difficulty"] == "easy"]
    hard = [f for f in facts if f["difficulty"] == "hard"]
    quiz = []
    for lst, n in ((easy, n_easy), (hard, n_hard)):
        quiz.extend(lst[:n])
    if len(quiz) < 4:
        rest = [f for f in facts if f not in quiz]
        quiz.extend(rest[: 4 - len(quiz)])
    return quiz[:4]


def grade_quiz(quiz, answers):
    results = []
    all_ok = True
    for i, item in enumerate(quiz):
        ans = (answers.get(str(i)) or answers.get(i) or "").strip()
        ok, score = engine.match_answer(ans, item["accepted"])
        results.append({"q": item["q"], "ok": ok, "score": round(score, 2)})
        if not ok:
            all_ok = False
    return all_ok, results


def save_quiz(token, quiz):
    conn = db.get_db()
    conn.execute("UPDATE invite_codes SET quiz=? WHERE token=?",
                 (json.dumps(quiz, ensure_ascii=False), token))
    conn.commit()
    conn.close()
