import 'data.dart';
import 'i18n.dart';

/// موتور تطبیق هوشمند شجره‌نامه — مکمل موتور نسبت‌شناسی.
///
/// وظیفه: هر نامی که کاربر در مصاحبهٔ شجره‌نامه وارد می‌کند را با
/// اطلاعات موجود در شجره‌نامهٔ فعلی تطبیق می‌دهد و تصمیم می‌گیرد:
///  • confirmed : با شجره‌نامه هم‌خوان است (گزارش لازم نیست)
///  • mismatch  : شجره‌نامه اسم دیگری دارد → گزارش مغایرت برای مدیر
///  • newname   : جایگاه خالی بود و کاربر پرش کرد → گزارش «اسم جدید»
///
/// دقت بالا = نرمال‌سازی کامل نویسه‌های فارسی/عربی + امتیازسازی چندلایه
/// (رشتهٔ کامل، نام کوچک، توکن‌ها) + بررسی‌های ساختاری (چرخه، هم‌جنسیتی،
/// جنسیت نقش، فوت/زنده، تکراری‌بودن) که همگی به‌صورت یادداشت روی گزارش
/// مدیر می‌نشینند تا او اشتباه وارد نکند.

class MatchNote {
  final String text;
  const MatchNote(this.text);
}

class MatchResult {
  final String kind; // confirmed | mismatch | newname
  final double confidence;
  final String? occupantId;
  final String occupantName;
  final List<String> notes;
  final List<String> candidateIds;

  const MatchResult({
    required this.kind,
    required this.confidence,
    this.occupantId,
    this.occupantName = '',
    this.notes = const [],
    this.candidateIds = const [],
  });
}

/// نرمال‌سازی نام: ی/ک عربی → فارسی، همزه‌ها و تنوین حذف، نیم‌فاصله و
/// فاصله‌های اضافه جمع، حروف کوچک لاتین.
String normName(String s) {
  var t = s.trim();
  final map = {
    'ي': tr('ی'),
    'ى': tr('ی'),
    'ئ': tr('ی'),
    'ك': tr('ک'),
    'ة': tr('ه'),
    'ۀ': tr('ه'),
    'ٱ': tr('ا'),
    'أ': tr('ا'),
    'إ': tr('ا'),
    'آ': tr('آ'),
    'ؤ': tr('و'),
    'ـ': '',
    '‌': '',
    '‏': '',
    '‎': '',
  };
  final b = StringBuffer();
  for (final r in t.runes) {
    var ch = String.fromCharCode(r);
    if (map.containsKey(ch)) {
      ch = map[ch]!;
    } else {
      // تنوین و حرکت‌ها
      if (r >= 0x064B && r <= 0x065F) continue;
      if (r == 0x0670) continue;
    }
    b.write(ch);
  }
  t = b.toString().toLowerCase();
  t = t.replaceAll(RegExp(r'[^ء-یa-z0-9\s]'), ' ');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t;
}

List<String> nameTokens(String s) =>
    normName(s).split(' ').where((t) => t.length > 1).toList();

int _lev(String a, String b) {
  if (a == b) return 0;
  final m = a.length, n = b.length;
  if (m == 0) return n;
  if (n == 0) return m;
  var prev = List<int>.generate(n + 1, (i) => i);
  var cur = List<int>.filled(n + 1, 0);
  for (var i = 1; i <= m; i++) {
    cur[0] = i;
    for (var j = 1; j <= n; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost]
          .reduce((x, y) => x < y ? x : y);
    }
    final tmp = prev;
    prev = cur;
    cur = tmp;
  }
  return prev[n];
}

double _ratio(String a, String b) {
  if (a.isEmpty && b.isEmpty) return 1;
  final d = _lev(a, b);
  final m = a.length > b.length ? a.length : b.length;
  return m == 0 ? 1 : 1 - d / m;
}

/// امتیاز شباهت دو نام در [0,1] — بهترین حالت از چند لایه.
double nameSimilarity(String a, String b) {
  final na = normName(a), nb = normName(b);
  if (na.isEmpty || nb.isEmpty) return 0;
  if (na == nb) return 1;
  var best = _ratio(na, nb);
  final ta = na.split(' '), tb = nb.split(' ');
  // نام کوچک (اولین واژه) مهم‌ترین بخش نام ایرانی است
  final g = _ratio(ta.first, tb.first);
  if (g > best) best = g * 0.98;
  // هم‌پوشانی توکن‌ها با وزن کمتر برای واژه‌های متداول
  final common = {tr('بن'), tr('پور'), tr('فرزند'), tr('پسر'), tr('دختر'), tr('ال')};
  final sa = ta.toSet(), sb = tb.toSet();
  final inter = sa.intersection(sb).length;
  final union = sa.union(sb).length;
  if (union > 0) {
    final j = inter / union;
    if (j * 0.95 > best) best = j * 0.95;
  }
  // نام کوچک یکسان + فامیلی متفاوت همچنان شباهت بالا می‌دهد
  if (ta.first == tb.first && best < 0.8) best = 0.8;
  // حذف واژه‌های متداول و مقایسهٔ دوباره
  final ca = ta.where((x) => !common.contains(x)).join(' ');
  final cb = tb.where((x) => !common.contains(x)).join(' ');
  final c2 = _ratio(ca, cb);
  if (c2 > best) best = c2;
  return best.clamp(0.0, 1.0);
}

bool _looksRoot(Person p) {
  final rd = p.rootDistance;
  if (rd != null && rd <= 1) return true;
  final n = normName('${p.name} ${p.given}');
  return n.contains('میر محمد خان') || n.contains('میرمحمدخان');
}

String? _genderCode(String gender) {
  switch (gender.trim().toLowerCase()) {
    case 'm':
    case 'male':
    case 'man':
    case 'مرد':
      return 'm';
    case 'f':
    case 'female':
    case 'woman':
    case 'زن':
      return 'f';
  }
  return null;
}

/// آیا `candidate` از نسل پایین‌ترِ `anchor` است؟ والدین هر دو طرف
/// بررسی می‌شوند؛ پیمایش یک‌طرفه می‌توانست چرخهٔ مسیر مادری را جا بیندازد.
bool _isDescendantOf(Person candidate, Person anchor, AppData data,
    {int maxDepth = 14}) {
  final visited = <String>{candidate.id};
  var frontier = <Person>[candidate];
  for (var depth = 0; depth < maxDepth && frontier.isNotEmpty; depth++) {
    final next = <Person>[];
    for (final person in frontier) {
      for (final parentId in <String>[person.fatherId, person.motherId]) {
        if (parentId.isEmpty) continue;
        if (parentId == anchor.id) return true;
        if (!visited.add(parentId)) continue;
        final parent = data.byId(parentId);
        if (parent != null) next.add(parent);
      }
    }
    frontier = next;
  }
  return false;
}

class TreeMatcher {
  final AppData data;
  TreeMatcher(this.data);

  /// تطبیق نام واردشده با جایگاه `field` روی `anchor`.
  /// field: 'f' پدر | 'm' مادر | 'pid' همسر | 'self'
  MatchResult matchSlot({
    required Person? anchor,
    required String field,
    required String entered,
    String? extraRoleGender, // جنسیت مورد انتظار نقش: 'm'/'f'
  }) {
    Person? occupant;
    if (anchor != null) {
      switch (field) {
        case 'f':
          occupant =
              anchor.fatherId.isNotEmpty ? data.byId(anchor.fatherId) : null;
          break;
        case 'm':
          occupant =
              anchor.motherId.isNotEmpty ? data.byId(anchor.motherId) : null;
          break;
        case 'pid':
          final partnerId = data.partnerIdOf(anchor.id);
          if (partnerId != null) occupant = data.byId(partnerId);
          break;
      }
    }
    return matchPerson(
      occupant: occupant,
      entered: entered,
      field: field,
      anchor: anchor,
    );
  }

  /// تطبیق با یک شخصِ مشخص (وقتی شناسه از قبل معلوم است)
  MatchResult matchPerson({
    required Person? occupant,
    required String entered,
    required String field,
    Person? anchor,
    bool? chosenAlive,
  }) {
    final notes = <String>[];
    final typed = entered.trim();
    if (typed.isEmpty) {
      return const MatchResult(kind: 'newname', confidence: 0);
    }

    // — جایگاه پر —
    if (occupant != null) {
      final sim = nameSimilarity(typed, occupant.name) >= 0.85 ||
          nameSimilarity(typed, occupant.given) >= 0.9;
      if (sim) {
        notes.addAll(_consistencyNotes(
            typed: typed,
            occupant: occupant,
            field: field,
            anchor: anchor,
            chosenAlive: chosenAlive));
        return MatchResult(
          kind: 'confirmed',
          confidence: 0.95,
          occupantId: occupant.id,
          occupantName: occupant.name,
          notes: notes,
        );
      }
      // مغایرت — یادداشت‌های ساختاری برای مدیر
      notes.add(trf('شجره‌نامه: «{0}» / کاربر: «{1}»', [occupant.name, typed]));
      notes.addAll(_consistencyNotes(
          typed: typed,
          occupant: occupant,
          field: field,
          anchor: anchor,
          chosenAlive: chosenAlive));
      final cands = _candidates(typed, anchor: anchor, field: field);
      if (cands.isNotEmpty) {
        notes.add(tr('احتمالاً منظور کاربر یکی از این افراد است: ') +
            cands
                .take(3)
                .map((p) =>
                    '${p.name}${p.given.isNotEmpty && p.given != p.name ? ' (${p.given})' : ''}')
                .join('، '));
      }
      return MatchResult(
        kind: 'mismatch',
        confidence: 1 - nameSimilarity(typed, occupant.name),
        occupantId: occupant.id,
        occupantName: occupant.name,
        notes: notes,
        candidateIds: cands.map((p) => p.id).toList(),
      );
    }

    // — جایگاه خالی —
    final cands = _candidates(typed, anchor: anchor, field: field);
    if (cands.isNotEmpty) {
      final top = cands.first;
      final sim = nameSimilarity(typed, top.name);
      if (sim >= 0.9) {
        notes.add(trf('شباهت بسیار بالا با «{0}» — احتمالاً همین شخص است', [top.name]));
      } else {
        notes.add(tr('نام‌های مشابه در شجره: ') +
            cands.take(3).map((p) => p.name).join('، '));
      }
    }
    if (anchor != null) {
      notes.addAll(_consistencyNotes(
          typed: typed,
          occupant: null,
          field: field,
          anchor: anchor,
          chosenAlive: chosenAlive));
    }
    return MatchResult(
      kind: 'newname',
      confidence: cands.isEmpty ? 0.6 : 0.75,
      notes: notes,
      candidateIds: cands.map((p) => p.id).toList(),
    );
  }

  /// Similar existing people for an explicit identity disambiguation prompt.
  List<Person> similarCandidates(
    String entered, {
    Person? anchor,
    required String field,
  }) =>
      _candidates(entered, anchor: anchor, field: field);

  /// انتخاب زنده/فوت برای یک شخصِ موجود → یادداشت مغایرت احتمالی
  List<String> aliveMismatch(Person occupant, bool chosenAlive) =>
      aliveNotes(occupant, chosenAlive);

  /// یادداشت‌های ساختاری/هوشمند: جنسیت نقش، فوت و زنده، چرخه، تکراری
  List<String> _consistencyNotes({
    required String typed,
    required Person? occupant,
    required String field,
    required Person? anchor,
    required bool? chosenAlive,
  }) {
    final out = <String>[];
    final data = this.data;

    // جنسیت مورد انتظار نقش
    String? want;
    if (field == 'f') want = 'm';
    if (field == 'm') want = 'f';
    if (field == 'pid' && anchor != null) {
      final anchorGender = _genderCode(anchor.gender);
      if (anchorGender == 'm') want = 'f';
      if (anchorGender == 'f') want = 'm';
    }
    final occupantGender =
        occupant == null ? null : _genderCode(occupant.gender);
    if (occupant != null &&
        want != null &&
        occupantGender != null &&
        occupantGender != want) {
      out.add(
          trf('هشدار: جنسیت این شخص در شجره «{0}» است ولی این نقش ', [occupantGender == 'm' ? tr('مرد') : tr('زن')]) +
          trf('{0} می‌خواهد', [want == 'm' ? tr('مرد') : tr('زن')]));
    }

    // فوت/زنده اگر کاربر انتخاب کرده باشد
    if (chosenAlive != null && occupant != null) {
      final treeAlive = !occupant.deceased;
      if (treeAlive != chosenAlive) {
        out.add(chosenAlive
            ? tr('شجره‌نامه این شخص را فوت‌شده ثبت کرده ولی کاربر گفته زنده است')
            : tr('شجره‌نامه این شخص را زنده ثبت کرده ولی کاربر گفته فوت شده است'));
      }
    }

    // چرخه: نام واردشده به یکی از نسل‌های پایین‌تر خودِ anchor مربوط است
    if (anchor != null) {
      final cands = _candidates(typed, anchor: anchor, field: field);
      for (final c in cands.take(3)) {
        if (_isDescendantOf(c, anchor, data)) {
          out.add(
              trf('هشدار: «{0}» در نسل پایین‌تر همین خانواده است — ورودی کاربر ممکن است چرخه ایجاد کند', [c.name]));
          break;
        }
      }
      // خودِ anchor یا همسرش نباید برای والدین نوشته شود
      if (nameSimilarity(typed, anchor.name) >= 0.9) {
        out.add(tr('هشدار: نام واردشده با خودِ همین شخص یکی است'));
      }
    }
    return out;
  }

  /// جست‌وجوی سراسری افراد شبیه به `entered` با فیلتر عقلانی
  List<Person> _candidates(String entered,
      {Person? anchor, required String field}) {
    final out = <Person>[];
    try {
      final found = data.search(entered, limit: 40);
      for (final p in found) {
        if (anchor != null && p.id == anchor.id) continue;
        final sim = nameSimilarity(entered, p.name);
        if (sim < 0.72) continue;
        // Filter only when both stored gender values are recognized. Unknown
        // values remain candidates rather than being silently discarded.
        final candidateGender = _genderCode(p.gender);
        if (field == 'f' && candidateGender == 'f') continue;
        if (field == 'm' && candidateGender == 'm') continue;
        if (field == 'pid' && anchor != null) {
          final anchorGender = _genderCode(anchor.gender);
          if (candidateGender != null && candidateGender == anchorGender) {
            continue;
          }
        }
        out.add(p);
      }
    } catch (_) {}
    out.sort((a, b) => nameSimilarity(entered, b.name)
        .compareTo(nameSimilarity(entered, a.name)));
    return out.take(5).toList();
  }

  /// آیا این شخص به ریشه (میرمحمدخان) رسیده؟
  bool isRoot(Person p) => _looksRoot(p);

  /// بررسی ریشه فقط با نام (برای مقادیر تایپ‌شده)
  bool isRootName(String s) {
    final n = normName(s);
    return n.contains('میر محمد خان') || n.contains('میرمحمدخان');
  }

  /// بررسی زنده/فوت هنگام انتخاب کاربر روی یک شخصِ موجود
  List<String> aliveNotes(Person occupant, bool chosenAlive) {
    final out = <String>[];
    if (occupant.deceased && chosenAlive) {
      out.add(tr('شجره‌نامه: فوت‌شده / کاربر: زنده'));
    }
    if (!occupant.deceased && !chosenAlive) {
      out.add(tr('شجره‌نامه: زنده / کاربر: فوت‌شده'));
    }
    return out;
  }
}
