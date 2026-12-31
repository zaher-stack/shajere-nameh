import 'dart:collection';
import 'i18n.dart';
import 'data.dart';
import 'privacy.dart';
import 'session.dart';
import 'engine.dart' show bestLineage, ancestorMap;

/// بازسازی مسیر رو به بالا از روی نقشهٔ والدهای BFS (O(عمق) به‌جای BFS مجدد)
List<String> _reconstructPath(Map<String, String> prev, String startId, String endId) {
  final path = <String>[endId];
  var cur = endId;
  final guard = <String>{endId};
  while (cur != startId) {
    final p = prev[cur];
    if (p == null || p == cur || !guard.add(p)) break;
    path.add(p);
    cur = p;
  }
  return path.reversed.toList();
}

/// مسیر خالص پدری (فقط یال‌های fatherId) از شخص تا ریشه
List<String> purePaternalChain(Person from) {
  final data = AppData.instance;
  final chain = <String>[from.id];
  final seen = <String>{from.id};
  var cur = from.id;
  for (var i = 0; i < 64; i++) {
    final per = data.byId(cur);
    if (per == null || per.fatherId.isEmpty || !seen.add(per.fatherId)) break;
    chain.add(per.fatherId);
    cur = per.fatherId;
  }
  return chain;
}

/// آیا تمام یال‌های یک مسیر فقط از خط پدری (fatherId) عبور می‌کنند؟
bool isPurePaternalPath(List<String> path) {
  if (path.length < 2) return true;
  final data = AppData.instance;
  for (var i = 0; i < path.length - 1; i++) {
    final child = data.byId(path[i]);
    if (child == null || child.fatherId != path[i + 1]) return false;
  }
  return true;
}

List<String>? upwardPathTo(Person from, String toId) {
  if (from.id == toId) return [from.id];
  final data = AppData.instance;
  final prev = <String, String>{from.id: from.id};
  final q = Queue<String>()..add(from.id);
  while (q.isNotEmpty) {
    final cur = q.removeFirst();
    final per = data.byId(cur);
    if (per == null) continue;
    for (final par in [per.fatherId, per.motherId]) {
      if (par.isEmpty || prev.containsKey(par)) continue;
      prev[par] = cur;
      if (par == toId) {
        return _reconstructPath(prev, from.id, toId);
      }
      q.add(par);
    }
  }
  return null;
}

String sideOfEdge(String childId, String parentId) {
  final c = AppData.instance.byId(childId);
  if (c == null) return '';
  if (c.fatherId == parentId) return 'P';
  if (c.motherId == parentId) return 'M';
  return '';
}

String sideOfPath(List<String> path) {
  if (path.length < 2) return '';
  return sideOfEdge(path[0], path[1]);
}

class CommonLink {
  final String id;
  final int dA;
  final int dB;
  final List<String> pathA;
  final List<String> pathB;
  CommonLink(this.id, this.dA, this.dB, this.pathA, this.pathB);

  bool get isPurePatrilineal =>
      isPurePaternalPath(pathA) && isPurePaternalPath(pathB);

  /// تعداد یال‌های مادری در کل مسیر دوطرفه (برای مرتب‌سازی دقیق)
  int get maternalSteps {
    final data = AppData.instance;
    var m = 0;
    for (final path in [pathA, pathB]) {
      for (var i = 0; i < path.length - 1; i++) {
        final child = data.byId(path[i]);
        if (child != null && child.fatherId != path[i + 1]) m++;
      }
    }
    return m;
  }

  /// رتبهٔ دقیق مسیر:
  /// 0 = خط پدری خالص (بالاترین اولویت)
  /// 1 = شروع از خط پدری هر دو طرف (P/P)
  /// 2 = ترکیبی (X)
  /// 3 = خط مادری (M/M)
  int get priorityRank {
    if (isPurePatrilineal) return 0;
    if (type == 'P') return 1;
    if (type == 'X') return 2;
    return 3;
  }

  String get type {
    if (isPurePatrilineal) return 'P';
    final sa = sideOfPath(pathA);
    final sb = sideOfPath(pathB);
    if (sa == 'P' && sb == 'P') return 'P';
    if (sa == 'M' && sb == 'M') return 'M';
    if (sa.isEmpty && sb.isNotEmpty) return sb;
    if (sb.isEmpty && sa.isNotEmpty) return sa;
    return 'X';
  }
}

/// موتور مسیریابی دوطرفه (الگوی گوگل‌مپ):
/// ۱) مسیر خالص خط پدری (A → پدر… ↔ B → پدر…) را دقیقاً اول استخراج می‌کند.
/// ۲) دو جبههٔ BFS همزمان از A و B با Queue (O(1)) گسترش می‌یابند و تمام
///    نقاط مشترک واقعی را بدون تکرار، بدون حذف مسیر پدری و با کمترین گام
///    جمع‌آوری و رتبه‌بندی می‌کنند.
List<CommonLink> commonLinks(Person a, Person b) {
  final data = AppData.instance;
  final found = <String, CommonLink>{};

  // گام ۱: کشف قطعی نزدیک‌ترین نقطهٔ اشتراک خط پدری خالص
  final patA = purePaternalChain(a);
  final patB = purePaternalChain(b);
  final idxPatA = <String, int>{for (var i = 0; i < patA.length; i++) patA[i]: i};
  for (var j = 0; j < patB.length; j++) {
    final id = patB[j];
    final i = idxPatA[id];
    if (i != null) {
      found[id] = CommonLink(id, i, j, patA.sublist(0, i + 1), patB.sublist(0, j + 1));
      break;
    }
  }

  // گام ۲: جستجوی دوطرفهٔ لایه‌به‌لایه از هر دو طرف (گوگل‌مپ)
  final distA = <String, int>{a.id: 0};
  final prevA = <String, String>{a.id: a.id};
  final qA = Queue<String>()..add(a.id);

  final distB = <String, int>{b.id: 0};
  final prevB = <String, String>{b.id: b.id};
  final qB = Queue<String>()..add(b.id);

  void stepFrom(
    Queue<String> q,
    Map<String, int> distSelf,
    Map<String, String> prevSelf,
    Map<String, int> distOther,
    Map<String, String> prevOther,
    bool isSideA,
  ) {
    final layerCount = q.length;
    for (var k = 0; k < layerCount; k++) {
      final cur = q.removeFirst();
      final dSelf = distSelf[cur]!;
      if (dSelf >= 24) continue;
      final per = data.byId(cur);
      if (per == null) continue;
      // اولویت بررسی پدر قبل از مادر برای انتخاب کوتاه‌ترین مسیر پدری
      for (final par in [per.fatherId, per.motherId]) {
        if (par.isEmpty || distSelf.containsKey(par)) continue;
        distSelf[par] = dSelf + 1;
        prevSelf[par] = cur;
        q.add(par);
        final dOther = distOther[par];
        if (dOther != null) {
          final pa = isSideA
              ? _reconstructPath(prevSelf, a.id, par)
              : _reconstructPath(prevOther, a.id, par);
          final pb = isSideA
              ? _reconstructPath(prevOther, b.id, par)
              : _reconstructPath(prevSelf, b.id, par);
          final dA = isSideA ? dSelf + 1 : dOther;
          final dB = isSideA ? dOther : dSelf + 1;
          final candidate = CommonLink(par, dA, dB, pa, pb);
          final existing = found[par];
          if (existing == null ||
              candidate.priorityRank < existing.priorityRank ||
              (candidate.priorityRank == existing.priorityRank &&
                  (candidate.dA + candidate.dB) < (existing.dA + existing.dB))) {
            found[par] = candidate;
          }
        }
      }
    }
  }

  // حالت‌های مستقیم: یکی جد دیگری است
  while (qA.isNotEmpty || qB.isNotEmpty) {
    if (qA.isNotEmpty && (qA.length <= qB.length || qB.isEmpty)) {
      stepFrom(qA, distA, prevA, distB, prevB, true);
    } else if (qB.isNotEmpty) {
      stepFrom(qB, distB, prevB, distA, prevA, false);
    }
  }
  // بررسی حالت مستقیم a ∈ ancestors(b) یا b ∈ ancestors(a)
  if (distB.containsKey(a.id) && !found.containsKey(a.id)) {
    final pb = _reconstructPath(prevB, b.id, a.id);
    found[a.id] = CommonLink(a.id, 0, distB[a.id]!, [a.id], pb);
  }
  if (distA.containsKey(b.id) && !found.containsKey(b.id)) {
    final pa = _reconstructPath(prevA, a.id, b.id);
    found[b.id] = CommonLink(b.id, distA[b.id]!, 0, pa, [b.id]);
  }

  final out = found.values.toList();
  // حذف نقاط مشترکِ ردّی که از خودِ طرفِ دیگر عبور می‌کنند (مثل مادر→پدرِ مادر که مادر را «خاله» می‌کرد!)
  out.removeWhere((c) {
    if (c.dA > 0 && c.dB > 0) {
      if (c.pathA.contains(b.id) || c.pathB.contains(a.id)) return true;
    }
    return false;
  });
  // مرتب‌سازی: ۰) رابطهٔ مستقیم (پدر/مادر/فرزند/جد/نوه)  ۱) خط پدری خالص  ۲) شروع پدری  ۳) ترکیبی  ۴) مادری؛
  // در هر گروه: کوتاه‌ترین فاصله و کمترین گام مادری
  out.sort((x, y) {
    final xDirect = (x.dA == 0 || x.dB == 0) ? 0 : 1;
    final yDirect = (y.dA == 0 || y.dB == 0) ? 0 : 1;
    if (xDirect != yDirect) return xDirect.compareTo(yDirect);
    if (xDirect == 0) {
      final d = (x.dA + x.dB).compareTo(y.dA + y.dB);
      if (d != 0) return d;
    }
    final pr = x.priorityRank.compareTo(y.priorityRank);
    if (pr != 0) return pr;
    final ms = x.maternalSteps.compareTo(y.maternalSteps);
    if (ms != 0) return ms;
    final c = (x.dA + x.dB).compareTo(y.dA + y.dB);
    if (c != 0) return c;
    return x.dA.compareTo(y.dA);
  });
  return out;
}

/// آیا a و b عضو خانوادهٔ مستقیم (پدر/فرزند یا برادر/خواهر) هستند؟
/// برای چنین افرادی «نقطهٔ اشتراک نیاکان» نمایش داده نمی‌شود؛
/// خودِ نسبت مستقیم کافی است.
bool isDirectFamily(Person a, Person b) {
  if (a.id == b.id) return false;
  if (a.fatherId == b.id ||
      a.motherId == b.id ||
      b.fatherId == a.id ||
      b.motherId == a.id) {
    return true;
  }
  // برادر/خواهر (کامل یا ناتنی): والد مشترک
  for (final p in [a.fatherId, a.motherId]) {
    if (p.isEmpty) continue;
    if (p == b.fatherId || p == b.motherId) return true;
  }
  return false;
}

List<String> fullChain(Person p, String throughId) {
  final up = upwardPathTo(p, throughId) ?? [p.id];
  final node = AppData.instance.byId(throughId) ?? p;
  final tail = bestLineage(node);
  if (tail == null) return up;
  return [...up, ...tail.skip(1)];
}

/// برچسب دقیق پدر/مادر: اول جنسیت واقعی، سپس نوع پیوند (تشخیص داده‌ی جابه‌جا)
String parentNounOf(Person child, String parentId) {
  final p = AppData.instance.byId(parentId);
  final g = p?.gender ?? '';
  if (g == 'Female') return tr('مادر');
  if (g == 'Male') return tr('پدر');
  return child.fatherId == parentId ? tr('پدر') : tr('مادر');
}

/// جمله‌ی ساده‌ی مسیر: «شما فرزند X، X فرزند Y است»
String routeSentence(List<String> path, String you) {
  final data = AppData.instance;
  final names = <String>[];
  for (var i = 1; i < path.length; i++) {
    final per = data.byId(path[i]);
    if (per != null) names.add(_name(per));
  }
  if (names.isEmpty) return '';
  if (names.length == 1) return trf('{0} فرزندِ {1} است.', [you, names[0]]);
  final parts = <String>[trf('{0} فرزندِ {1}', [you, names.first])];
  for (var i = 0; i < names.length - 1; i++) {
    parts.add(trf('{0} فرزندِ {1}', [names[i], names[i + 1]]));
  }
  return parts.join('، ') + tr(' است.');
}

class Kinship {
  final String term;
  final String explanation;

  /// خطوطی که باید بولد و واضح نمایش داده شوند (مثل جملهٔ برادری نیاها)
  final List<String> bold;
  const Kinship(this.term, this.explanation, [this.bold = const []]);
}

String _name(Person p) => displayNameFor(p,
    myId: Session.myId, isAdmin: Session.isAdmin, comparison: true);

String _sibWord(String g) {
  if (g == 'Male') return tr('برادر');
  if (g == 'Female') return tr('خواهر');
  return tr('خواهر یا برادر');
}

String _prefix(String g) {
  if (g == 'Male') return tr('پسر');
  if (g == 'Female') return tr('دختر');
  return tr('فرزند');
}

String _uncleWord(String g, String side) {
  if (side == 'M') return g == 'Female' ? tr('خاله') : tr('دایی');
  return g == 'Female' ? tr('عمه') : tr('عمو');
}

String _descTerm(int depth, String g) {
  if (depth <= 1) return _prefix(g);
  if (depth == 2) return tr('نوه');
  if (depth == 3) return tr('نتیجه');
  if (depth == 4) return tr('نبیره');
  if (depth == 5) return tr('ندیده');
  return trf('نواده‌ی {0} نسلی', [depth]);
}

String _descPhrase(int depth, String g) {
  if (depth <= 1) return '${_prefix(g)}ِ';
  if (depth == 2) return tr('نوه‌ی');
  if (depth == 3) return tr('نتیجه‌ی');
  if (depth == 4) return tr('نبیره‌ی');
  if (depth == 5) return tr('ندیده‌ی');
  return trf('نواده‌ی ({0} نسلی)', [depth]);
}

String _ancTerm(int depth, String g) {
  if (depth <= 1) return g == 'Female' ? tr('مادر') : tr('پدر');
  if (depth == 2) return g == 'Female' ? tr('مادربزرگ') : tr('پدربزرگ');
  if (depth == 3) return g == 'Female' ? tr('جدّه') : tr('جدّ');
  return trf('نیای {0} نسلی', [depth]);
}

String _sibPhrase(String g1, String g2) {
  if (g1 == g2) return _sibWord(g1);
  return tr('خواهر و برادر');
}

class _Answer {
  final String term;
  final List<String> lines;
  final List<String> bold;
  _Answer(this.term, this.lines, [this.bold = const []]);
}

/// نسبت حاصل از یک پیوند ازدواج (عروس/داماد/زن پسرعمو/پدرزن ...)
class _Hit {
  final String term;
  final String line;
  _Hit(this.term, this.line);
}

String _is(String you) =>
    (you == 'شما' || you == tr('شما')) ? tr('شماست') : trf('{0} است', [you]);

String _uncleWordForLevel(String g, String side, int dA) {
  final base = _uncleWord(g, side);
  if (dA <= 2) return base;
  if (dA == 3) return trf('{0} بزرگ', [base]);
  return trf('{0} درجه‌ی {1}', [base, dA - 1]);
}

_Answer _solve(Person a, Person b, CommonLink c, String you,
    {bool withAnchor = true}) {
  final data = AppData.instance;
  final pathA = c.pathA;
  final pathB = c.pathB;
  final dA = c.dA;
  final dB = c.dB;
  final C = data.byId(c.id)!;
  final Y = data.byId(pathA[dA > 0 ? dA - 1 : 0])!;
  final X = data.byId(pathB[dB > 0 ? dB - 1 : 0])!;

  /// جملهٔ لنگر: نسبتِ نزدیک‌ترین بستگانِ هم‌سطحِ دو طرف —
  /// مثلاً «پدر او پسرخالهٔ پدر شما است» یا «مادر او خالهٔ پدر شما است».
  /// همین جمله، نسبت‌هایی مثل «پسرخالهٔ پدرم» و «پدرهایمان پسرخاله‌اند» را
  /// صریح و حرفه‌ای بیان می‌کند.
  String? _anchorLine() {
    if (!withAnchor || dA < 2 || dB < 2) return null;
    if (pathA.length < 2 || pathB.length < 2) return null;
    final u = data.byId(pathA[1]);
    final v = data.byId(pathB[1]);
    if (u == null || v == null || u.id == v.id) return null;
    final uc = commonLinks(u, v);
    if (uc.isEmpty) return null;
    final t = _solve(u, v, uc.first, you, withAnchor: false).term;
    final uRel = _ancTerm(1, u.gender);
    final vRel = _ancTerm(1, v.gender);
    return trf('{0} ({1}ِ {2}) {3}ِ {4} ({5}ِ {6}) است', [_name(v), vRel, _name(b), t, _name(u), uRel, you]);
  }

  if (dA == 0) {
    // pathB از خودِ b شروع می‌شود (b، پدرش، پدربزرگش…)؛ routeSentence هم
    // همین ترتیب را می‌خواهد — برگرداندن آن باعث می‌شد فرزند «فرزندِ خودش» شود.
    return _Answer(
      _descTerm(dB, b.gender),
      [
        trf('{0} {1} {2} است؛ ', [_name(b), _descPhrase(dB, b.gender), _name(a)]) +
            trf('یعنی {0} {1}', [_descTerm(dB, b.gender), _is(you)]),
        trf('مسیر اتصال: {0}', [routeSentence(pathB, _name(b))]),
      ],
    );
  }
  if (dB == 0) {
    final isMom = b.gender == 'Female' ||
        (b.gender != 'Male' && sideOfPath(pathA) == 'M');
    String term;
    if (dA == 1) {
      term = isMom ? tr('مادر') : tr('پدر');
    } else if (dA == 2) {
      final midSide = sideOfEdge(pathA[0], pathA[1]) == 'M' ? tr('مادری') : tr('پدری');
      term = '${isMom ? 'مادربزرگ' : 'پدربزرگ'} $midSide';
    } else if (dA == 3) {
      term = isMom ? tr('جدّه') : tr('جدّ');
    } else {
      term = trf('نیای {0} نسلی', [dA]);
    }
    return _Answer(
      term,
      [
        '${_name(b)} $term ${_is(you)}',
        trf('مسیر اتصال: {0}', [routeSentence(pathA, you)]),
      ],
    );
  }

  final side =
      dA >= 2 ? sideOfEdge(pathA[dA - 2], pathA[dA - 1]) : '';

  if (dA == 1 && dB == 1) {
    return _Answer(
      _sibWord(b.gender),
      [
        '${_name(b)} ${_sibWord(b.gender)} ${_is(you)}؛ ' +
            trf('هر دو فرزندِ {0} هستید.', [_name(C)]),
      ],
    );
  }

  if (dB == 1) {
    final term = _uncleWordForLevel(b.gender, side, dA);
    final yRel = _ancTerm(dA - 1, Y.gender);
    return _Answer(
      term,
      [
        trf('{0} {1}ِ {2} ({3} {4}) است، ', [_name(b), _sibWord(b.gender), _name(Y), yRel, you]) +
            trf('یعنی {0} {1}.', [term, you]),
      ],
    );
  }

  if (dA == 1) {
    final sib = _sibWord(X.gender);
    final term = dB == 2
        ? '${_prefix(b.gender)}ِ $sib'
        : '${_descPhrase(dB - 1, b.gender)} $sib';
    return _Answer(
      term,
      [
        trf('{0} ({1} {2}) {3}ِ {4} است.', [_name(X), sib, you, _ancTerm(dB - 1, X.gender), _name(b)]),
        trf('{0} {1} {2} است، ', [_name(b), _descPhrase(dB - 1, b.gender), _name(X)]) +
            trf('یعنی {0} {1}.', [term, you]),
      ],
    );
  }

  // dA >= 2 && dB >= 2 — cousins (equal or removed)
  final uncle = _uncleWord(X.gender, side);
  final uncleForA = _uncleWordForLevel(X.gender, side, dA);
  String term;
  if (dA == dB) {
    final level = dA - 1;
    term = '${_prefix(b.gender)} $uncle${level >= 2 ? ' درجه‌ی $level' : ''}';
  } else if (dB > dA) {
    final k = data.byId(pathB[dB - dA])!;
    final level = dA - 1;
    final cousin = '${_prefix(k.gender)} $uncle${level >= 2 ? ' درجه‌ی $level' : ''}';
    term = '${_descPhrase(dB - dA, b.gender)} $cousin';
  } else {
    final z = data.byId(pathA[dA - dB])!;
    final level = dB - 1;
    final cousin = '${_prefix(b.gender)} $uncle${level >= 2 ? ' درجه‌ی $level' : ''}';
    term = '$cousinِ ${_ancTerm(dA - dB, z.gender)}';
  }

  final yRel = _ancTerm(dA - 1, Y.gender);
  final xRel = _ancTerm(dB - 1, X.gender);
  final siblingLine =
      trf('{0} ({1} {2}) و {3} ({4}ِ {5}) ', [_name(Y), yRel, you, _name(X), xRel, _name(b)]) +
      trf('{0} هستند.', [_sibPhrase(Y.gender, X.gender)]);
  final conclusion =
      trf('{0} {1} {2} است، ', [_name(b), _descPhrase(dB - 1, b.gender), _name(X)]) +
      trf('یعنی {0} {1}.', [term, you]);
  final anchor = _anchorLine();
  final lines = <String>[
    if (anchor != null) anchor,
    siblingLine,
    '${_name(X)} $uncleForA ${_is(you)}',
    conclusion,
  ];
  return _Answer(
    term,
    lines,
    [if (anchor != null) anchor, siblingLine, conclusion],
  );
}

/// نسبتِ خونیِ خالص بین دو نفر (بدون احتساب پیوند ازدواج)؛
/// برای بیانِ «علاوه بر زن و شوهری، X و Y نسبت دیگری نیز دارند».
/// اگر نسبت خونی‌ای در کار نباشد null برمی‌گرداند.
String? bloodKinshipTerm(Person a, Person b, {String you = 'شما'}) {
  if (a.id == b.id) return null;
  final cs = commonLinks(a, b);
  if (cs.isEmpty) return null;
  return _solve(a, b, cs.first, you, withAnchor: false).term;
}

Kinship kinship(Person a, Person b, {String you = 'شما'}) {
  if (a.id == b.id) {
    return Kinship(tr('خود شخص'), tr('هر دو نفر یک شخص هستید.'));
  }
  final commons = commonLinks(a, b);
  _Answer? blood;
  if (commons.isNotEmpty) {
    blood = _solve(a, b, commons.first, you);
  }

  // ازدواج مستقیم
  if (a.partnerId == b.id || b.partnerId == a.id) {
    if (blood != null) {
      // خویشاوند خونی + ازدواج (مثلاً پسرعمو/دخترعمویی که با هم ازدواج کرده‌اند)
      final m = trf('{0} و {1} با هم ازدواج کرده‌اند؛ ', [_name(a), _name(b)]) +
          trf('نسبت خونی آن‌ها «{0}» است.', [blood.term]);
      final bLines =
          blood.bold.isNotEmpty ? blood.bold : [blood.lines.first];
      return Kinship(
          blood.term, [m, ...blood.lines].join('\n'), [m, ...bLines]);
    }
    final line = trf('{0} همسر {1}.', [_name(b), _is(you)]);
    return Kinship(tr('همسر'), line, [line]);
  }

  // پیوند ازدواج با یکی از خویشاوندان خونی (عروس/داماد/زن پسرعمو/شوهر دخترخاله ...)
  final into = _marriedIntoBlood(a, b, you);
  // خویشاوند خونی همسر (پدرزن/مادرشوهر/برادرزن ...)
  final via = _marriedViaSpouse(a, b, you);

  if (blood != null) {
    final extra = into ?? via;
    if (extra != null) {
      final bLines =
          blood.bold.isNotEmpty ? blood.bold : [blood.lines.first];
      return Kinship(
        blood.term,
        [...blood.lines, extra.line].join('\n'),
        [...bLines, extra.line],
      );
    }
    final bLines =
        blood.bold.isNotEmpty ? blood.bold : [blood.lines.first];
    return Kinship(blood.term, blood.lines.join('\n'), bLines);
  }
  if (into != null) {
    return Kinship(into.term, into.line, [into.line]);
  }
  if (via != null) {
    return Kinship(via.term, via.line, [via.line]);
  }

  // باجناق/جاری: همسرانشان خواهر یا برادر یکدیگرند
  final data = AppData.instance;
  final spA = a.partnerId.isNotEmpty ? data.byId(a.partnerId) : null;
  final spB = b.partnerId.isNotEmpty ? data.byId(b.partnerId) : null;
  if (spA != null && spB != null && spA.id != spB.id) {
    final cs = commonLinks(spA, spB);
    if (cs.isNotEmpty) {
      final t = _solve(spA, spB, cs.first, you, withAnchor: false).term;
      if (t == tr('خواهر') || t == tr('برادر')) {
        final bothMale = a.gender == 'Male' && b.gender == 'Male';
        final bothFemale = a.gender == 'Female' && b.gender == 'Female';
        if (bothMale || bothFemale) {
          final term = bothMale ? tr('باجناق') : tr('جاری');
          final link = bothMale ? tr('خواهرند') : tr('برادرند');
          final line = trf('{0} و {1} با هم {2}‌اند؛ ', [_name(a), _name(b), term]) +
              trf('همسرانشان {0}.', [link]);
          return Kinship(term, line, [line]);
        }
      }
    }
  }

  return Kinship(
    tr('خویشاوند از راه ازدواج'),
    trf('نیای مشترک ثبت‌شده‌ای بین {0} و {1} نیست؛ نسبت احتمالاً از راه ازدواج است.', [you, _name(b)]),
  );
}

/// آیا b با یکی از خویشاوندان خونی a ازدواج کرده است؟
_Hit? _marriedIntoBlood(Person a, Person b, String you) {
  // خانوادهٔ مستقیم (پدر/مادر/فرزند/خواهر/برادر): نسبت خونی مقدم است؛
  // والدِ واقعی هرگز «پدرخوانده/نامادری» و فرزند واقعی هرگز «عروس/داماد» نامیده نمی‌شود.
  if (isDirectFamily(a, b)) return null;
  final data = AppData.instance;
  // کاندیدا: خویشاوندان خونی a (نیاها + فرزندان هر نیا + فرزندان و نوه‌های a)
  final anc = ancestorMap(a);
  final cands = <String>{...anc.keys};
  for (final id in anc.keys) {
    cands.addAll(data.childrenIds(id));
  }
  for (final k in data.childrenIds(a.id)) {
    cands.add(k);
    cands.addAll(data.childrenIds(k));
  }
  for (final u in cands) {
    if (u == a.id) continue;
    final up = data.byId(u);
    if (up == null) continue;
    if (!(up.partnerId == b.id || b.partnerId == u)) continue;
    return _hitFor(a, up, b, you);
  }
  return null;
}

_Hit _hitFor(Person a, Person u, Person b, String you) {
  // فرزند مستقیم a → عروس / داماد
  if (u.fatherId == a.id || u.motherId == a.id) {
    final son = u.gender == 'Male';
    final term = son
        ? (b.gender == 'Female' ? tr('عروس') : tr('داماد'))
        : (b.gender == 'Male' ? tr('داماد') : tr('عروس'));
    final kin = son ? tr('پسر') : tr('دختر');
    final line = trf('{0} همسرِ {1} است؛ {2} {3}ِ {4} است، ', [_name(b), _name(u), _name(u), kin, you]) +
        trf('پس {0} {1}ِ {2} است.', [_name(b), term, you]);
    return _Hit(term, line);
  }
  // والدین a → نامادری / پدرخوانده
  if (u.id == a.fatherId || u.id == a.motherId) {
    final isF = u.id == a.fatherId;
    final term = isF
        ? (b.gender == 'Female' ? tr('نامادری') : tr('پدرخوانده'))
        : (b.gender == 'Male' ? tr('پدرخوانده') : tr('نامادری'));
    final line = trf('{0} همسرِ {1} ({2}ِ {3}) است؛ ', [_name(b), _name(u), isF ? tr('پدر') : tr('مادر'), you]) +
        trf('یعنی {0}ِ {1} است.', [term, you]);
    return _Hit(term, line);
  }
  // خویشاوند فرعی a (برادر، پسرعمو، دخترخاله، عمو ...) با b ازدواج کرده
  String t = tr('خویشاوند');
  final cs = commonLinks(a, u);
  if (cs.isNotEmpty) {
    t = _solve(a, u, cs.first, you).term;
  }
  final term = b.gender == 'Female' ? trf('زنِ {0}', [t]) : trf('شوهرِ {0}', [t]);
  final line = trf('{0} همسرِ {1} است؛ {2} {3}ِ {4} است، ', [_name(b), _name(u), _name(u), t, you]) +
      trf('پس {0} {1}ِ {2} است.', [_name(b), term, you]);
  return _Hit(term, line);
}

/// b خویشاوند خونی همسر a است (پدرزن، برادرشوهر، پسرعموی همسر ...)
_Hit? _marriedViaSpouse(Person a, Person b, String you) {
  final data = AppData.instance;
  final spId = a.partnerId;
  if (spId.isEmpty || spId == b.id) return null;
  final sp = data.byId(spId);
  if (sp == null) return null;
  final cs = commonLinks(sp, b);
  if (cs.isEmpty) return null;
  final t = _solve(sp, b, cs.first, you).term;
  final male = a.gender == 'Male';
  final String term;
  if (t == tr('پدر')) {
    term = male ? tr('پدرزن') : tr('پدرشوهر');
  } else if (t == tr('مادر')) {
    term = male ? tr('مادرزن') : tr('مادرشوهر');
  } else if (t == tr('برادر')) {
    term = male ? tr('برادرزن') : tr('برادرشوهر');
  } else if (t == tr('خواهر')) {
    term = male ? tr('خواهرزن') : tr('خواهرشوهر');
  } else {
    term = trf('{0}ِ همسر', [t]);
  }
  final line = trf('{0} {1}ِ همسر شما ({2}) است؛ ', [_name(b), t, _name(sp)]) +
      trf('یعنی {0}ِ {1} است.', [term, you]);
  return _Hit(term, line);
}
