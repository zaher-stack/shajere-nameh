from collections import deque


def _row(conn, pid):
    return conn.execute("SELECT * FROM persons WHERE id=?", (pid,)).fetchone()


def ancestor_map(conn, pid, max_depth=40):
    parent = {}
    q = deque([(pid, 0)])
    seen = {pid: 0}
    while q:
        cur, d = q.popleft()
        if d >= max_depth:
            continue
        r = _row(conn, cur)
        if not r:
            continue
        for p in (r["father_id"], r["mother_id"]):
            if p and p not in seen:
                seen[p] = d + 1
                q.append((p, d + 1))
    return seen


def lineage_to_root(conn, pid, root_id="START"):
    """زنجیرهٔ نسل تا ریشه — فقط از خط پدری (معیار ورود به برنامه)."""
    q = deque([(pid, [pid])])
    seen = {pid}
    while q:
        cur, path = q.popleft()
        if cur == root_id:
            return path
        r = _row(conn, cur)
        if not r:
            continue
        f = r["father_id"]
        if f and f not in seen:
            seen.add(f)
            q.append((f, path + [f]))
    return None


def name_of(conn, pid):
    r = _row(conn, pid)
    return (r["full_name"] if r else "") or "(نامشخص)"


def relationship(conn, a, b):
    if a == b:
        return "خود شخص"
    anc_a = ancestor_map(conn, a)
    anc_b = ancestor_map(conn, b)
    common = None
    best = 10 ** 9
    for cid, da in anc_a.items():
        if cid in anc_b:
            db_ = anc_b[cid]
            if da + db_ < best:
                best = da + db_
                common = (cid, da, db_)
    if not common:
        pa = _row(conn, a)
        pb = _row(conn, b)
        if pa and pb:
            if pa["partner_id"] == b:
                return "همسر"
            if pb["partner_id"] == a:
                return "همسر"
        return "خویشاوند از راه ازدواج یا پیوند ثبت‌نشده (نیای مشترک در داده‌ها پیدا نشد)"
    cid, da, db_ = common
    cname = name_of(conn, cid)
    ra = _row(conn, a)
    rb = _row(conn, b)
    ga = (ra["gender"] if ra else "") or ""
    gb = (rb["gender"] if rb else "") or ""

    direct_up = {1: "پدر/مادر", 2: "پدربزرگ/مادربزرگ", 3: "نیای ۳ نسلی (جدّ پدربزرگ)"}
    if da == 0:
        lbl = direct_up.get(db_, f"جدّ مستقیم {db_} نسلی")
        return f"{lbl} {name_of(conn, b)} — یعنی {name_of(conn, b)} نواده‌ی {name_of(conn, a)} است"
    if db_ == 0:
        lbl = direct_up.get(da, f"نواده‌ی {da} نسلی")
        return f"{lbl} {name_of(conn, b)} — یعنی {name_of(conn, a)} نواده‌ی {name_of(conn, b)} است"

    if da == 1 and db_ == 1:
        return "برادر" if gb == "Male" else "خواهر" if gb == "Female" else "برادر/خواهر"

    def label_person(g, base_m, base_f):
        return base_m if g == "Male" else base_f if g == "Female" else base_m + "/" + base_f

    if da == 1 and db_ == 2:
        return "برادرزاده" if gb == "Male" else "خواهرزاده" if gb == "Female" else "برادرزاده/خواهرزاده"
    if da == 2 and db_ == 1:
        return label_person(gb, "عمو/دایی", "عمه/خاله") + f" (نیای مشترک: {cname})"
    if da == 2 and db_ == 2:
        tag = "عموزاده/دایی‌زاده/عمه‌زاده/خاله‌زاده"
        return f"{tag} (پسرعمو درجه ۱ — نیای مشترک: {cname})"
    if da == db_:
        return f"پسرعمو/عموزاده درجه {da - 1} (نیای مشترک: {cname})"
    if da == 1:
        return f"خویشاوند نزدیک: فرزندِ نواده‌ی {db_ - 1} نسلی برادر/خواهر (نیای مشترک: {cname})"
    if db_ == 1:
        return f"خویشاوند نزدیک: نواده‌ی {da - 1} نسلی برادر/خواهر (نیای مشترک: {cname})"
    return f"خویشاوند با نیای مشترک «{cname}» — فاصله تا نیا: {da} و {db_} نسل"


def family_card(conn, pid):
    r = _row(conn, pid)
    if not r:
        return None
    anc = ancestor_map(conn, pid)
    line = lineage_to_root(conn, pid)
    father = _row(conn, r["father_id"]) if r["father_id"] else None
    mother = _row(conn, r["mother_id"]) if r["mother_id"] else None
    partner = _row(conn, r["partner_id"]) if r["partner_id"] else None
    kids = conn.execute(
        "SELECT * FROM persons WHERE father_id=? OR mother_id=?", (pid, pid)
    ).fetchall()
    sub = None
    if r["sub_clan_id"]:
        sub = conn.execute("SELECT * FROM sub_clans WHERE id=?", (r["sub_clan_id"],)).fetchone()
    chain = []
    if line:
        for x in line:
            p = _row(conn, x)
            chain.append({"id": x, "name": (p["full_name"] if p else "") or "(نامشخص)"})
    return {
        "person": r,
        "father": father,
        "mother": mother,
        "partner": partner,
        "children": kids,
        "sub_clan": sub,
        "lineage": chain,
        # فقط خط پدری (نسل تا میر محمد خان)
        "root_distance": (len(line) - 1) if line else None,
    }
