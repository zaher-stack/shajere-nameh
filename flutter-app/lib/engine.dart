import 'data.dart';
import 'i18n.dart';

final titleTokens = {
  tr('حاج'), tr('حاجی'), tr('حاجیه'), tr('مام'), tr('ماما'), tr('وستا'), tr('میر'), tr('میرزا'),
  tr('خان'), tr('خانم'), tr('بیگم'), tr('بگ'), tr('آغا'), tr('آقا'), tr('شیخ'), tr('ملا'), tr('مولانا'),
  tr('سید'), tr('سیده'), tr('بابا'), tr('دکتر'), tr('مهندس'), tr('استاد'), tr('شازاده'), tr('سردار'),
  tr('سرهنگ'), tr('ستوان'), tr('استوار'), tr('گروهبان'), tr('سرباز'), tr('نایب'), tr('والی'),
};

List<String> normTokens(String s) {
  final t = normKey(s);
  if (t.isEmpty) return [];
  return t.split(' ').where((x) => x.isNotEmpty).toList();
}

final _punctRe = RegExp(r'[()\[\]{}،,._\-*/\\|~+=<>@#$%^&!?;:]');
final _wsRe = RegExp(r'\s+');

List<String> strippedTokens(String s) {
  final toks = s
      .replaceAll(_punctRe, ' ')
      .split(_wsRe)
      .map((x) => normKey(x))
      .where((x) => x.isNotEmpty && x.length >= 2)
      .toList();
  return toks.where((t) => !titleTokens.contains(t)).toList();
}

List<String> extractAliases(String name) {
  final out = <String>[];
  final re = RegExp("[\"'«»]([^\"'«»]{2,40})[\"'«»]");
  for (final m in re.allMatches(name)) {
    final v = m.group(1)!.trim();
    if (v.isNotEmpty) out.add(v);
  }
  return out;
}

List<String> candidatesFor(Person p) {
  final out = <String>[];
  for (final v in [p.name, p.given, p.nickname]) {
    if (v.isNotEmpty && !out.contains(v)) out.add(v);
  }
  for (final a in extractAliases(p.name)) {
    if (!out.contains(a)) out.add(a);
  }
  final toks = strippedTokens(p.name);
  if (toks.length >= 3) {
    final first2 = toks.sublist(0, 2).join(' ');
    final last2 = toks.sublist(toks.length - 2).join(' ');
    if (!out.contains(first2)) out.add(first2);
    if (!out.contains(last2)) out.add(last2);
  }
  return out;
}

double scoreMatch(String answer, String expected) {
  final aFull = normKey(answer);
  final eFull = normKey(expected);
  if (aFull.isEmpty || eFull.isEmpty) return 0;
  if (aFull == eFull) return 1.0;
  final aToks = strippedTokens(answer);
  final eToks = strippedTokens(expected);
  if (aToks.isEmpty || eToks.isEmpty) return 0;
  final joinedA = aToks.join();
  if (joinedA.length < 3) return 0;
  final aSet = aToks.toSet();
  final eSet = eToks.toSet();
  final sortedA = aToks.toList()..sort();
  final sortedE = eToks.toList()..sort();
  if (sortedA.join('|') == sortedE.join('|')) return 1.0;
  if (aToks.every((t) => eToks.contains(t))) return 0.95;
  final eKey = eToks.join();
  if (joinedA.length >= 4 && eKey.contains(joinedA)) return 0.9;
  final inter = aSet.intersection(eSet).length;
  final union = aSet.union(eSet).length;
  if (inter > 0 && inter / union >= 0.6 && inter >= (aToks.length > eToks.length ? aToks.length : eToks.length) - 1) {
    return 0.8;
  }
  if (aToks.length == 1 && eToks.length == 1) {
    final a = aToks[0];
    final e = eToks[0];
    if (a.length >= 4 && e.length >= 4 && (a.length - e.length).abs() <= 2) {
      if (a.startsWith(e.substring(0, 4))) return 0.75;
      if (e.startsWith(a.substring(0, 4))) return 0.75;
    }
  }
  return 0;
}

/// تطابق سخت‌گیرانه مخصوص احراز هویت: پس از حذف القاب و نرمال‌سازی
/// حروف عربی/فارسی و نیم‌فاصله، فقط تساوی دقیقِ کامل توکن‌ها مجاز است.
/// از برخورد خطرناک نام‌های مشابه مثل «روژین» و «روژینا» کاملاً جلوگیری می‌کند.
double scoreMatchStrict(String answer, String expected) {
  final aFull = normKey(answer);
  final eFull = normKey(expected);
  if (aFull.isEmpty || eFull.isEmpty) return 0;
  if (aFull == eFull) return 1.0;
  final aToks = strippedTokens(answer);
  final eToks = strippedTokens(expected);
  if (aToks.isEmpty || eToks.isEmpty) return 0;
  final aSorted = aToks.toList()..sort();
  final eSorted = eToks.toList()..sort();
  if (aSorted.join('|') == eSorted.join('|')) return 1.0;
  // فاصله/نیم‌فاصله نادیده گرفته می‌شود: «محمدکریم» = «محمد کریم»
  if (aToks.join() == eToks.join()) return 1.0;
  // فقط اگر همهٔ کلمات ورودی، دقیقاً (حرف‌به‌حرف) برابر یک کلمهٔ کامل در نام مرجع باشند
  final eSet = eToks.toSet();
  if (aToks.every(eSet.contains)) return 0.95;
  return 0;
}

bool matchAnswerStrict(String answer, List<String> candidates) {
  for (final c in candidates) {
    if (scoreMatchStrict(answer, c) >= 0.95) return true;
  }
  return false;
}

/// تطابق دقیق نام کوچکِ خود شخص (نباید «روژینا» با «روژین» یکی گرفته شود).
bool matchFirstNameStrict(String answer, Person p) {
  final aToks = strippedTokens(answer);
  if (aToks.isEmpty) return false;
  final givenToks = p.given.isNotEmpty ? strippedTokens(p.given) : <String>[];
  if (givenToks.isNotEmpty) {
    final gSet = givenToks.toSet();
    if (aToks.every(gSet.contains) &&
        (aToks.length == 1 ? givenToks.first == aToks.first : aToks.length == givenToks.length)) {
      return true;
    }
    // «محمدکریم» با «محمد کریم» (بدون حساسیت به فاصله/نیم‌فاصله) یکی است
    if (aToks.join() == givenToks.join()) return true;
    // نام‌های مستعار داخل گیومه (مثل «...»)
    for (final alias in extractAliases(p.name)) {
      if (scoreMatchStrict(answer, alias) >= 0.95) return true;
    }
    if (p.nickname.isNotEmpty && scoreMatchStrict(answer, p.nickname) >= 0.95) {
      return true;
    }
    return false;
  }
  final nameToks = strippedTokens(p.name);
  if (nameToks.isEmpty) return false;
  // اگر فقط یک کلمه وارد شده، باید دقیقاً برابر نام اول (توکن نخست) یا کل نام باشد
  if (aToks.length == 1) {
    final joinedFirst2 =
        nameToks.length >= 2 ? '${nameToks[0]}${nameToks[1]}' : '';
    return nameToks.first == aToks.first ||
        aToks.first == joinedFirst2 ||
        extractAliases(p.name).any((al) => scoreMatchStrict(answer, al) >= 0.95) ||
        (p.nickname.isNotEmpty && scoreMatchStrict(answer, p.nickname) >= 0.95);
  }
  final nSet = nameToks.toSet();
  return aToks.every(nSet.contains) || aToks.join() == nameToks.join();
}

bool matchAnswer(String answer, List<String> candidates, {double threshold = 0.75}) {
  var best = 0.0;
  for (final c in candidates) {
    final s = scoreMatch(answer, c);
    if (s > best) best = s;
    if (best >= 1.0) return true;
  }
  return best >= threshold;
}

/// جنسیت واقعی بر اساس نام (رفع جابه‌جایی‌های احتمالی در داده)
String smartGender(Person p) {
  final n = p.name + ' ' + p.nickname;
  if (n.contains('خانم') || n.contains('بیگم') || n.contains('سیده')) {
    return 'Female';
  }
  final maleTokens = ['بگ', 'خان', 'آقا', 'میرزا', 'ملا', 'سرهنگ', 'نایب'];
  for (final t in maleTokens) {
    if (n.contains(t)) return 'Male';
  }
  return p.gender;
}

class QuizItem {
  final String q;
  final List<String> accepted;
  final String difficulty;
  QuizItem(this.q, this.accepted, this.difficulty);
}

bool usableName(Person? p) {
  if (p == null) return false;
  final n = p.name.trim();
  if (n.isEmpty) return false;
  if (n.startsWith('؟') || n.startsWith('?')) return false;
  if (RegExp(r'^x+\s', caseSensitive: false).hasMatch(n)) return false;
  if (RegExp(r'^\d+$').hasMatch(n)) return false;
  return true;
}

List<QuizItem> buildQuiz(Person p) {
  final data = AppData.instance;
  final facts = <QuizItem>[];

  void add(String q, Person? target, String difficulty) {
    if (!usableName(target)) return;
    final cands = candidatesFor(target!);
    if (cands.isNotEmpty) facts.add(QuizItem(q, cands, difficulty));
  }

  void addName(String q, String name, String difficulty) {
    final n = name.trim();
    if (n.isEmpty || n.startsWith('؟') || n.startsWith('?')) return;
    facts.add(QuizItem(q, [n], difficulty));
  }

  final father = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
  final mother = p.motherId.isNotEmpty ? data.byId(p.motherId) : null;
  add(tr('نام پدر شما چیست؟'), father, 'easy');
  add(tr('نام مادر شما چیست؟'), mother, 'easy');
  if (father != null && father.fatherId.isNotEmpty) {
    add(tr('نام پدربزرگ پدری شما چیست؟'), data.byId(father.fatherId), 'hard');
  }
  if (father != null) {
    final names = <String>[];
    for (final sid in data.siblingsIds(father.id)) {
      final u = data.byId(sid);
      if (u != null && u.gender == 'Male' && usableName(u)) {
        for (final c in candidatesFor(u)) {
          if (!names.contains(c)) names.add(c);
        }
      }
    }
    if (names.isNotEmpty) {
      facts.add(QuizItem(tr('نام یکی از عموهای خود را بنویسید.'), names, 'hard'));
    }
  }
  addName(tr('نام روستا یا محله‌ی اصلی خانواده‌ی پدری شما (نام خانوادگی در زمان تولد) چیست؟'),
      p.surnameAtBirth, 'hard');
  addName(tr('نام همسر شما چیست؟'), p.partnerName, 'easy');
  final kidNames = <String>[];
  for (final kid in data.childrenIds(p.id)) {
    final k = data.byId(kid);
    if (k != null && usableName(k)) {
      for (final c in candidatesFor(k)) {
        if (!kidNames.contains(c)) kidNames.add(c);
      }
    }
  }
  if (kidNames.isNotEmpty) {
    facts.add(QuizItem(tr('نام یکی از فرزندان خود را بنویسید.'), kidNames, 'easy'));
  }
  final sibNames = <String>[];
  for (final sid in data.siblingsIds(p.id)) {
    final s = data.byId(sid);
    if (s != null && usableName(s)) {
      for (final c in candidatesFor(s)) {
        if (!sibNames.contains(c)) sibNames.add(c);
      }
    }
  }
  if (sibNames.isNotEmpty) {
    facts.add(QuizItem(tr('نام یکی از برادران یا خواهران خود را بنویسید.'), sibNames, 'easy'));
  }
  addName(tr('محل تولد شما کجاست؟'), p.birthPlace, 'hard');

  final easy = facts.where((f) => f.difficulty == 'easy').toList();
  final hard = facts.where((f) => f.difficulty == 'hard').toList();
  final quiz = <QuizItem>[];
  quiz.addAll(easy.take(2));
  quiz.addAll(hard.take(2));
  for (final f in facts) {
    if (quiz.length >= 4) break;
    if (!quiz.contains(f)) quiz.add(f);
  }
  return quiz.take(4).toList();
}

Map<String, int> ancestorMap(Person p, {int maxDepth = 40}) {
  final data = AppData.instance;
  final seen = <String, int>{p.id: 0};
  final queue = <List<dynamic>>[[p.id, 0]];
  while (queue.isNotEmpty) {
    final cur = queue.removeAt(0);
    final id = cur[0] as String;
    final d = cur[1] as int;
    if (d >= maxDepth) continue;
    final per = data.byId(id);
    if (per == null) continue;
    for (final par in [per.fatherId, per.motherId]) {
      if (par.isNotEmpty && !seen.containsKey(par)) {
        seen[par] = d + 1;
        queue.add([par, d + 1]);
      }
    }
  }
  return seen;
}

List<String>? lineageToRoot(Person p, {String rootId = 'START'}) {
  final data = AppData.instance;
  final queue = <List<dynamic>>[[p.id, <String>[p.id]]];
  final seen = <String>{p.id};
  while (queue.isNotEmpty) {
    final cur = queue.removeAt(0);
    final id = cur[0] as String;
    final path = cur[1] as List<String>;
    if (id == rootId) return path;
    final per = data.byId(id);
    if (per == null) continue;
    for (final par in [per.fatherId, per.motherId]) {
      if (par.isNotEmpty && !seen.contains(par)) {
        seen.add(par);
        queue.add([par, [...path, par]]);
      }
    }
  }
  return null;
}

List<String> paternalChain(Person p) {
  final data = AppData.instance;
  final chain = <String>[p.id];
  final seen = <String>{p.id};
  var cur = p;
  while (cur.fatherId.isNotEmpty && !seen.contains(cur.fatherId)) {
    final f = data.byId(cur.fatherId);
    if (f == null) break;
    seen.add(f.id);
    chain.add(f.id);
    cur = f;
  }
  return chain;
}

List<String>? lineageToRootPaternal(Person p, {String rootId = 'START'}) {
  final chain = paternalChain(p);
  return chain.last == rootId ? chain : null;
}

List<String>? lineageToRootMaternal(Person p, {String rootId = 'START'}) {
  final data = AppData.instance;
  if (p.motherId.isEmpty) return null;
  final m = data.byId(p.motherId);
  if (m == null) return null;
  final sub = lineageToRoot(m, rootId: rootId);
  if (sub == null) return null;
  return [p.id, ...sub];
}

String relationship(Person a, Person b) {
  final data = AppData.instance;
  if (a.id == b.id) return tr('خود شخص');
  if (a.partnerId == b.id || b.partnerId == a.id) return tr('همسر');
  final ancA = ancestorMap(a);
  final ancB = ancestorMap(b);
  String? commonId;
  var da = 0, db = 0, best = 1 << 30;
  ancA.forEach((cid, d1) {
    final d2 = ancB[cid];
    if (d2 != null && d1 + d2 < best) {
      best = d1 + d2;
      commonId = cid;
      da = d1;
      db = d2;
    }
  });
  if (commonId == null) {
    return tr('خویشاوند از راه ازدواج یا پیوند ثبت‌نشده (نیای مشترک پیدا نشد)');
  }
  final cname = data.byId(commonId!)?.displayName ?? tr('نامشخص');
  final gb = b.gender;

  String label(String g, String m, String f) {
    if (g == 'Male') return m;
    if (g == 'Female') return f;
    return '$m/$f';
  }

  String childWord(Person child, int gens) {
    final g = smartGender(child);
    if (gens == 1) {
      return g == 'Male' ? tr('پسر') : g == 'Female' ? tr('دختر') : tr('فرزند');
    }
    if (gens == 2) {
      return g == 'Male' ? tr('نوه‌ی پسری') : g == 'Female' ? tr('نوه‌ی دختری') : tr('نوه');
    }
    return g == 'Male'
        ? tr('نواده‌ی پسری')
        : g == 'Female'
            ? tr('نواده‌ی دختری')
            : trf('نواده‌ی {0} نسلی', [gens]);
  }

  if (da == 0) {
    final g = smartGender(b);
    final lbl = db == 1
        ? (g == 'Male' ? tr('پدر') : g == 'Female' ? tr('مادر') : tr('والد'))
        : db == 2
            ? (g == 'Male' ? tr('پدربزرگ') : g == 'Female' ? tr('مادربزرگ') : tr('جد'))
            : trf('جدّ {0} نسلی', [db]);
    return trf('{0} {1} — یعنی {2} {3} {4} است', [lbl, b.displayName, a.displayName, childWord(a, db), b.displayName]);
  }
  if (db == 0) {
    final g = smartGender(a);
    final lbl = da == 1
        ? (g == 'Male' ? tr('پدر') : g == 'Female' ? tr('مادر') : tr('والد'))
        : da == 2
            ? (g == 'Male' ? tr('پدربزرگ') : g == 'Female' ? tr('مادربزرگ') : tr('جد'))
            : trf('جدّ {0} نسلی', [da]);
    return trf('{0} {1} — یعنی {2} {3} {4} است', [lbl, a.displayName, b.displayName, childWord(b, da), a.displayName]);
  }
  if (da == 1 && db == 1) return label(gb, tr('برادر'), tr('خواهر'));
  if (da == 1 && db == 2) return label(gb, tr('برادرزاده'), tr('خواهرزاده'));
  if (da == 2 && db == 1) {
    return trf('{0} (نیای مشترک: {1})', [label(gb, tr('عمو/دایی'), tr('عمه/خاله')), cname]);
  }
  if (da == 2 && db == 2) {
    return trf('عموزاده/دایی‌زاده/عمه‌زاده/خاله‌زاده (پسرعمو درجه ۱ — نیای مشترک: {0})', [cname]);
  }
  if (da == db) {
    return trf('پسرعمو/عموزاده درجه {0} (نیای مشترک: {1})', [da - 1, cname]);
  }
  return trf('خویشاوند با نیای مشترک «{0}» — فاصله تا نیا: {1} و {2} نسل', [cname, da, db]);
}

List<String>? bestLineage(Person p, {String rootId = 'START'}) {
  final data = AppData.instance;
  final dist = <String, int>{p.id: 0};
  final prev = <String, String>{};
  final viaMother = <String, int>{p.id: 0};
  final queue = <List<dynamic>>[[0, 0, p.id]];
  String? end;
  while (queue.isNotEmpty) {
    queue.sort((a, b) => (a[0] as int).compareTo(b[0] as int));
    final cur = queue.removeAt(0);
    final cost = cur[0] as int;
    final moms = cur[1] as int;
    final id = cur[2] as String;
    if (id == rootId) {
      end = id;
      break;
    }
    if (cost > (dist[id] ?? 1 << 30)) continue;
    final per = data.byId(id);
    if (per == null) continue;
    final links = [
      [per.fatherId, 1, 0],
      [per.motherId, 3, 1],
    ];
    for (final l in links) {
      final par = l[0] as String;
      if (par.isEmpty) continue;
      final nc = cost + (l[1] as int);
      final nm = moms + (l[2] as int);
      if (nc < (dist[par] ?? 1 << 30)) {
        dist[par] = nc;
        viaMother[par] = nm;
        prev[par] = id;
        queue.add([nc, nm, par]);
      }
    }
  }
  if (end == null) return null;
  final path = <String>[end];
  var cur = end;
  while (prev.containsKey(cur)) {
    cur = prev[cur]!;
    path.add(cur);
  }
  return path.reversed.toList();
}

int maternalLinksIn(List<String> path) {
  final data = AppData.instance;
  var n = 0;
  for (var i = 1; i < path.length; i++) {
    final per = data.byId(path[i - 1]);
    if (per != null && per.motherId == path[i]) n++;
  }
  return n;
}
