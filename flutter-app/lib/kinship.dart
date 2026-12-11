import 'data.dart';
import 'privacy.dart';
import 'session.dart';
import 'engine.dart' show bestLineage;

List<String>? upwardPathTo(Person from, String toId) {
  if (from.id == toId) return [from.id];
  final data = AppData.instance;
  final prev = <String, String>{from.id: from.id};
  final q = <String>[from.id];
  while (q.isNotEmpty) {
    final cur = q.removeAt(0);
    final per = data.byId(cur);
    if (per == null) continue;
    for (final par in [per.fatherId, per.motherId]) {
      if (par.isEmpty || prev.containsKey(par)) continue;
      prev[par] = cur;
      if (par == toId) {
        final path = <String>[toId];
        var c = prev[toId]!;
        while (c != from.id) {
          path.add(c);
          c = prev[c]!;
        }
        path.add(from.id);
        return path.reversed.toList();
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

  String get type {
    final sa = sideOfPath(pathA);
    final sb = sideOfPath(pathB);
    if (sa == 'P' && sb == 'P') return 'P';
    if (sa == 'M' && sb == 'M') return 'M';
    if (sa.isEmpty && sb.isNotEmpty) return sb;
    if (sb.isEmpty && sa.isNotEmpty) return sa;
    return 'X';
  }
}

List<CommonLink> commonLinks(Person a, Person b) {
  final data = AppData.instance;
  final seen = <String, int>{a.id: 0};
  final q = <String>[a.id];
  while (q.isNotEmpty) {
    final cur = q.removeAt(0);
    final d = seen[cur]!;
    final per = data.byId(cur);
    if (per == null) continue;
    for (final par in [per.fatherId, per.motherId]) {
      if (par.isNotEmpty && !seen.containsKey(par)) {
        seen[par] = d + 1;
        q.add(par);
      }
    }
  }
  final out = <CommonLink>[];
  final seenB = <String, int>{b.id: 0};
  final qb = <String>[b.id];
  final parentsB = <String, String>{};
  while (qb.isNotEmpty) {
    final cur = qb.removeAt(0);
    final d = seenB[cur]!;
    if (seen.containsKey(cur)) {
      final pa = upwardPathTo(a, cur);
      final pb = upwardPathTo(b, cur);
      if (pa != null && pb != null) {
        out.add(CommonLink(cur, seen[cur]!, d, pa, pb));
      }
    }
    final per = data.byId(cur);
    if (per == null) continue;
    for (final par in [per.fatherId, per.motherId]) {
      if (par.isNotEmpty && !seenB.containsKey(par)) {
        seenB[par] = d + 1;
        parentsB[par] = cur;
        qb.add(par);
      }
    }
  }
  out.sort((x, y) {
    final c = (x.dA + x.dB).compareTo(y.dA + y.dB);
    if (c != 0) return c;
    return x.dB.compareTo(y.dB);
  });
  return out;
}

List<String> fullChain(Person p, String throughId) {
  final up = upwardPathTo(p, throughId) ?? [p.id];
  final node = AppData.instance.byId(throughId) ?? p;
  final tail = bestLineage(node);
  if (tail == null) return up;
  return [...up, ...tail.skip(1)];
}

class Kinship {
  final String term;
  final String explanation;
  const Kinship(this.term, this.explanation);
}

String _name(Person p) => displayNameFor(p,
    myId: Session.myId, isAdmin: Session.isAdmin, comparison: true);

String _sibWord(String g) {
  if (g == 'Male') return 'برادر';
  if (g == 'Female') return 'خواهر';
  return 'خواهر یا برادر';
}

String _prefix(String g) {
  if (g == 'Male') return 'پسر';
  if (g == 'Female') return 'دختر';
  return 'فرزند';
}

String _uncleWord(String g, String side) {
  if (side == 'M') return g == 'Female' ? 'خاله' : 'دایی';
  return g == 'Female' ? 'عمه' : 'عمو';
}

String _descTerm(int depth, String g) {
  if (depth <= 1) return _prefix(g);
  if (depth == 2) return 'نوه';
  if (depth == 3) return 'نتیجه';
  if (depth == 4) return 'نبیره';
  if (depth == 5) return 'ندیده';
  return 'نواده‌ی $depth نسلی';
}

String _descPhrase(int depth, String g) {
  if (depth <= 1) return '${_prefix(g)}ِ';
  if (depth == 2) return 'نوه‌ی';
  if (depth == 3) return 'نتیجه‌ی';
  if (depth == 4) return 'نبیره‌ی';
  if (depth == 5) return 'ندیده‌ی';
  return 'نواده‌ی ($depth نسلی)';
}

String _ancTerm(int depth, String g) {
  if (depth <= 1) return g == 'Female' ? 'مادر' : 'پدر';
  if (depth == 2) return g == 'Female' ? 'مادربزرگ' : 'پدربزرگ';
  if (depth == 3) return g == 'Female' ? 'جدّه' : 'جدّ';
  return 'نیای $depth نسلی';
}

String _sibPhrase(String g1, String g2) {
  if (g1 == g2) return _sibWord(g1);
  return 'خواهر و برادر';
}

class _Answer {
  final String term;
  final List<String> lines;
  _Answer(this.term, this.lines);
}

String _is(String you) => you == 'شما' ? 'شماست' : '$you است';

String _uncleWordForLevel(String g, String side, int dA) {
  final base = _uncleWord(g, side);
  if (dA <= 2) return base;
  if (dA == 3) return '$base بزرگ';
  return '$base درجه‌ی ${dA - 1}';
}

_Answer _solve(Person a, Person b, CommonLink c, String you) {
  final data = AppData.instance;
  final pathA = c.pathA;
  final pathB = c.pathB;
  final dA = c.dA;
  final dB = c.dB;
  final C = data.byId(c.id)!;
  final Y = data.byId(pathA[dA > 0 ? dA - 1 : 0])!;
  final X = data.byId(pathB[dB > 0 ? dB - 1 : 0])!;

  if (dA == 0) {
    return _Answer(
      _descTerm(dB, b.gender),
      [
        '${_name(b)} ${_descPhrase(dB, b.gender)} ${_name(a)} است؛ '
            'یعنی ${_descTerm(dB, b.gender)} ${_is(you)}',
      ],
    );
  }
  if (dB == 0) {
    return _Answer(
      _ancTerm(dA, b.gender),
      [
        '${_name(b)} ${_ancTerm(dA, b.gender)} ${_is(you)} '
            '($dA نسل بالاتر از $you).',
      ],
    );
  }

  final side =
      dA >= 2 ? sideOfEdge(pathA[dA - 2], pathA[dA - 1]) : '';

  if (dA == 1 && dB == 1) {
    return _Answer(
      _sibWord(b.gender),
      [
        '${_name(b)} ${_sibWord(b.gender)} ${_is(you)}؛ '
            'هر دو فرزندِ ${_name(C)} هستید.',
      ],
    );
  }

  if (dB == 1) {
    final term = _uncleWordForLevel(b.gender, side, dA);
    final yRel = _ancTerm(dA - 1, Y.gender);
    return _Answer(
      term,
      [
        '${_name(b)} ${_sibWord(b.gender)}ِ ${_name(Y)} ($yRel $you) است، '
            'یعنی $term $you.',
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
        '${_name(X)} ($sib $you) ${_ancTerm(dB - 1, X.gender)}ِ ${_name(b)} است.',
        '${_name(b)} ${_descPhrase(dB - 1, b.gender)} ${_name(X)} است، '
            'یعنی $term $you.',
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
  return _Answer(
    term,
    [
      '${_name(Y)} ($yRel $you) و ${_name(X)} ($xRelِ ${_name(b)}) '
          '${_sibPhrase(Y.gender, X.gender)} هستند.',
      '${_name(X)} $uncleForA ${_is(you)}',
      '${_name(b)} ${_descPhrase(dB - 1, b.gender)} ${_name(X)} است، '
          'یعنی $term $you.',
    ],
  );
}

Kinship kinship(Person a, Person b, {String you = 'شما'}) {
  if (a.id == b.id) {
    return Kinship('خود شخص', 'هر دو نفر یک شخص هستید.');
  }
  if (a.partnerId == b.id || b.partnerId == a.id) {
    return Kinship('همسر', '${_name(b)} همسر ${_is(you)}');
  }
  final commons = commonLinks(a, b);
  if (commons.isEmpty) {
    return Kinship(
      'خویشاوند از راه ازدواج',
      'نیای مشترک ثبت‌شده‌ای بین $you و ${_name(b)} نیست؛ نسبت احتمالاً از راه ازدواج است.',
    );
  }
  final c = commons.first;
  final ans = _solve(a, b, c, you);
  return Kinship(ans.term, ans.lines.join('\n'));
}
