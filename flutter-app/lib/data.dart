import 'dart:convert';
import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'crypto.dart';

class Person {
  final String id, name, given, surnameNow, surnameAtBirth, nickname, gender;
  final bool deceased;
  final String fatherId, motherId, partnerId, partnerName;
  final String birthYear, birthPlace, bio, mobile, address, profession;
  int? subClanId, rootDistance;

  Person({
    required this.id,
    required this.name,
    required this.given,
    required this.surnameNow,
    required this.surnameAtBirth,
    required this.nickname,
    required this.gender,
    required this.deceased,
    required this.fatherId,
    required this.motherId,
    required this.partnerId,
    required this.partnerName,
    required this.birthYear,
    required this.birthPlace,
    required this.bio,
    required this.mobile,
    required this.address,
    required this.profession,
    this.subClanId,
    this.rootDistance,
  });

  factory Person.fromJson(Map<String, dynamic> j) {
    return Person(
      id: j['id'] as String,
      name: j['name'] as String,
      given: j['given'] as String,
      surnameNow: j['sn'] as String,
      surnameAtBirth: j['sab'] as String,
      nickname: j['nick'] as String,
      gender: j['g'] as String,
      deceased: (j['d'] as num) == 1,
      fatherId: j['f'] as String,
      motherId: j['m'] as String,
      partnerId: j['pid'] as String,
      partnerName: j['pn'] as String,
      birthYear: j['by'] as String,
      birthPlace: j['bp'] as String,
      bio: j['bio'] as String,
      mobile: j['mob'] as String,
      address: j['addr'] as String,
      profession: j['prof'] as String,
      subClanId: (j['sc'] as num?)?.toInt(),
      rootDistance: (j['rd'] as num?)?.toInt(),
    );
  }

  String get displayName => name.isEmpty ? '(نامشخص)' : name;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'given': given,
        'sn': surnameNow,
        'sab': surnameAtBirth,
        'nick': nickname,
        'g': gender,
        'd': deceased ? 1 : 0,
        'f': fatherId,
        'm': motherId,
        'pid': partnerId,
        'pn': partnerName,
        'by': birthYear,
        'bp': birthPlace,
        'bio': bio,
        'mob': mobile,
        'addr': address,
        'prof': profession,
        'sc': subClanId,
        'rd': rootDistance,
      };
}

class SubClan {
  final int id;
  final String name, anchor, desc;
  final int? parent, council;

  SubClan({
    required this.id,
    required this.name,
    required this.anchor,
    required this.desc,
    this.parent,
    this.council,
  });

  factory SubClan.fromJson(Map<String, dynamic> j) {
    return SubClan(
      id: (j['id'] as num).toInt(),
      name: j['name'] as String,
      anchor: j['anchor'] as String,
      desc: j['desc'] as String,
      parent: (j['parent'] as num?)?.toInt(),
      council: (j['council'] as num?)?.toInt(),
    );
  }
}

const titleWords = {
  'حاج',
  'حاجی',
  'حاجیه',
  'مام',
  'ماما',
  'وستا',
  'میر',
  'میرزا',
  'خان',
  'خانم',
  'بیگم',
  'بگ',
  'آغا',
  'آقا',
  'شیخ',
  'ملا',
  'مولانا',
  'سید',
  'سیده',
  'بابا',
  'دکتر',
  'مهندس',
  'استاد',
  'شازاده',
  'سردار',
};

String shortName(String full) {
  final parts = full.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  final kept = parts.where((p) => !titleWords.contains(p)).toList();
  if (kept.isEmpty) return full;
  return kept.length <= 2 ? kept.join(' ') : kept.sublist(0, 2).join(' ');
}

class _SearchEntry {
  final String nameKey;
  final String givenKey;
  final List<String> ownToks;
  final List<String> relToks;
  final String fullJoined;

  _SearchEntry(
      this.nameKey, this.givenKey, this.ownToks, this.relToks, this.fullJoined);
}

class _ParsedBundle {
  final Map<String, Person> persons;
  final List<dynamic> clansJson;
  final List<dynamic> eventsJson;
  _ParsedBundle(this.persons, this.clansJson, this.eventsJson);
}

_ParsedBundle _parseBundle(Uint8List gz) {
  final map = jsonDecode(utf8.decode(gzip.decode(gz))) as Map<String, dynamic>;
  final persons = <String, Person>{};
  for (final p in map['persons'] as List) {
    final per = Person.fromJson(p as Map<String, dynamic>);
    persons[per.id] = per;
  }
  return _ParsedBundle(persons, map['clans'] as List, map['events'] as List);
}

class AppData {
  AppData._();
  static final AppData instance = AppData._();

  late Map<String, Person> persons;
  late Map<String, List<String>> children;
  late List<SubClan> clans;
  late List<Map<String, dynamic>> events;
  final Map<String, _SearchEntry> _index = {};
  bool loaded = false;
  int feVersion = 0;

  String? _passphrase;
  Uint8List? lastGz;

  void setPassphrase(String p) => _passphrase = p;

  Future<void> load(String passphrase) async {
    _passphrase = passphrase;
    Uint8List? gz;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/data.enc');
      if (await f.exists()) {
        gz = await decryptBundle(await f.readAsBytes(), passphrase);
      }
    } catch (_) {}
    try {
      gz ??= await _loadBundled(passphrase);
    } catch (_) {
      gz = null;
    }
    if (gz == null) {
      ensureLoaded();
      throw Exception('decrypt-failed');
    }
    await _populate(gz);
  }

  Future<Uint8List?> _loadBundled(String passphrase) async {
    final bytes =
        (await rootBundle.load('assets/data.enc')).buffer.asUint8List();
    return decryptBundle(bytes, passphrase);
  }

  void ensureLoaded() {
    if (!loaded) {
      persons = {};
      children = {};
      clans = [];
      events = [];
      loaded = true;
    }
  }

  Future<void> _populate(Uint8List gz) async {
    lastGz = gz;
    final parsed = await Isolate.run(() => _parseBundle(gz));
    persons = parsed.persons;
    children = {};
    for (final per in persons.values) {
      if (per.fatherId.isNotEmpty) {
        children.putIfAbsent(per.fatherId, () => []).add(per.id);
      }
      if (per.motherId.isNotEmpty) {
        children.putIfAbsent(per.motherId, () => []).add(per.id);
      }
    }
    clans = parsed.clansJson
        .map((c) => SubClan.fromJson(c as Map<String, dynamic>))
        .toList();
    events = parsed.eventsJson
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    // بازمحاسبهٔ نسل و ایندکس جستجو — خارج از ترد اصلی (رفع لگ هنگام همگام‌سازی)
    await _rebuildDerived();
    loaded = true;
  }

  Future<bool> changePassphrase(String newPass) async {
    final gz = lastGz;
    if (gz == null || _passphrase == null) return false;
    try {
      final enc = await encryptBundle(gz, newPass);
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/data.enc').writeAsBytes(enc);
      _passphrase = newPass;
      return true;
    } catch (_) {
      return false;
    }
  }

  Person? byId(String id) => persons[id];

  Future<bool> swapData(Uint8List encBlob) async {
    final pass = _passphrase;
    if (pass == null) return false;
    final gz = await decryptBundle(encBlob, pass);
    if (gz == null) return false;
    try {
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/data.enc').writeAsBytes(encBlob);
      await _populate(gz);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> replacePersons(Map<String, Person> newPersons,
      {int? version, String? passphrase}) async {
    persons = newPersons;
    children = {};
    for (final per in persons.values) {
      if (per.fatherId.isNotEmpty) {
        children.putIfAbsent(per.fatherId, () => []).add(per.id);
      }
      if (per.motherId.isNotEmpty) {
        children.putIfAbsent(per.motherId, () => []).add(per.id);
      }
    }
    _computeSubClan();
    await _rebuildDerived();
    if (version != null) feVersion = version;
    loaded = true;
    final pass = passphrase ?? _passphrase;
    if (pass != null) {
      try {
        final map = {
          'persons': persons.values.map((p) => p.toJson()).toList(),
          'clans': clans
              .map((c) => {
                    'id': c.id,
                    'name': c.name,
                    'anchor': c.anchor,
                    'parent': c.parent,
                    'desc': c.desc,
                    'council': c.council,
                  })
              .toList(),
          'events': events,
        };
        // jsonEncode + gzip — سنگین‌ترین بخش ذخیره‌سازی؛ در isolate جدا
        final gzBytes = await Isolate.run(() {
          final raw = utf8.encode(jsonEncode(map));
          return Uint8List.fromList(gzip.encode(raw));
        });
        final enc = await encryptBundle(gzBytes, pass);
        final dir = await getApplicationDocumentsDirectory();
        await File('${dir.path}/data.enc').writeAsBytes(enc);
      } catch (_) {}
    }
    return true;
  }

  void _computeSubClan() {
    final anchors = <String, int>{};
    for (final c in clans) {
      if (c.anchor.isNotEmpty) anchors[c.anchor] = c.id;
    }
    final subOf = <String, int?>{};

    void bfs(String source, void Function(String, int) visit) {
      final q = <List<dynamic>>[
        [source, 0]
      ];
      final seen = <String>{source};
      while (q.isNotEmpty) {
        final cur = q.removeAt(0);
        final id = cur[0] as String;
        final d = cur[1] as int;
        visit(id, d);
        if (d >= 45) continue;
        for (final ch in children[id] ?? const <String>[]) {
          if (!seen.contains(ch)) {
            seen.add(ch);
            q.add([ch, d + 1]);
          }
        }
      }
    }

    for (final e in anchors.entries) {
      subOf[e.key] = e.value;
    }
    for (final e in anchors.entries) {
      bfs(e.key, (id, d) {
        if (id != e.key && !subOf.containsKey(id)) subOf[id] = e.value;
      });
    }
    for (final p in persons.values) {
      p.subClanId = subOf[p.id] ?? (p.id == 'START' ? anchors['START'] : null);
    }
  }

  /// بازسازی نسل + ایندکس جستجو خارج از ترد اصلی — رفع لگِ هنگام
  /// همگام‌سازی داده‌ها و شروع برنامه (لگ ۱۵ ثانیه‌ای چت/بروزرسانی)
  Future<void> _rebuildDerived() async {
    final ps = persons;
    try {
      final res = await Isolate.run(() {
        return <String, Object?>{
          'rd': AppData.rdMapPure(ps),
          'idx': AppData.indexMapPure(ps),
        };
      });
      final rd = (res['rd'] as Map).cast<String, int>();
      final idx = (res['idx'] as Map).cast<String, _SearchEntry>();
      for (final p in ps.values) {
        p.rootDistance = rd[p.id];
      }
      _index
        ..clear()
        ..addAll(idx);
    } catch (_) {
      // در صورت شکست isolate، همان محاسبهٔ همگام
      recomputeLineageDistances();
      _buildSearchIndex();
    }
  }

  /// نسل تا ریشه (میر محمد خان) — فقط از خط پدری.
  /// ورود به برنامه صرفاً برای فرزندان پدری طایفه مجاز است؛
  /// نسبت‌شناسی به‌وسیلهٔ مسیرهای مادری همچنان محاسبه می‌شود.
  void recomputeLineageDistances() {
    final dist = rdMapPure(persons);
    for (final p in persons.values) {
      p.rootDistance = dist[p.id];
    }
  }

  /// نسخهٔ خالص فاصلهٔ نسل تا ریشه — قابل اجرا در isolate
  static Map<String, int> rdMapPure(Map<String, Person> persons) {
    final pat = <String, List<String>>{};
    for (final per in persons.values) {
      if (per.fatherId.isNotEmpty) {
        pat.putIfAbsent(per.fatherId, () => []).add(per.id);
      }
    }
    final dist = <String, int>{};
    if (persons.containsKey('START')) {
      final q = <List<dynamic>>[
        ['START', 0]
      ];
      final seen = <String>{'START'};
      while (q.isNotEmpty) {
        final cur = q.removeAt(0);
        final id = cur[0] as String;
        final d = cur[1] as int;
        dist[id] = d;
        if (d >= 45) continue;
        for (final ch in pat[id] ?? const <String>[]) {
          if (!seen.contains(ch)) {
            seen.add(ch);
            q.add([ch, d + 1]);
          }
        }
      }
    }
    return dist;
  }

  String describe(Person p) {
    final parts = <String>[];
    final father = p.fatherId.isNotEmpty ? byId(p.fatherId) : null;
    if (father != null && father.name.isNotEmpty) {
      parts.add('فرزند ${shortName(father.name)}');
    }
    if (p.surnameAtBirth.isNotEmpty) {
      parts.add('اهل ${p.surnameAtBirth}');
    } else if (p.surnameNow.isNotEmpty) {
      parts.add('اهل ${p.surnameNow}');
    }
    if (p.subClanId != null) {
      final c = clanById(p.subClanId!);
      if (c != null) parts.add('شاخه‌ی ${c.name}');
    }
    return parts.join(' · ');
  }

  List<Person> search(String q, {int limit = 100}) {
    final qToks = q
        .replaceAll(RegExp(r'[()\[\]{}،,._\-*/\\|~+=<>@#$%^&!?;:]'), ' ')
        .split(RegExp(r'\s+'))
        .map((x) => normKey(x))
        .where((x) => x.isNotEmpty)
        .toList();
    if (qToks.isEmpty) return [];
    final queryKey = qToks.join();
    final scored = <Person, double>{};
    for (final p in persons.values) {
      final e = _index[p.id];
      if (e == null) continue;
      var total = 0.0;
      var ok = true;
      for (final t in qToks) {
        final s1 = _tokenScore(t, e.ownToks);
        final s2 = _tokenScore(t, e.relToks);
        final best = s1 >= s2 ? s1 : s2 * 0.85;
        if (best <= 0) {
          ok = false;
          break;
        }
        total += best;
      }
      if (!ok) continue;
      if (e.nameKey == queryKey) {
        total += 20;
      } else if (e.fullJoined.contains(queryKey)) {
        total += 8;
      }
      scored[p] = total;
    }
    final list = scored.keys.toList()
      ..sort((a, b) {
        final c = scored[b]!.compareTo(scored[a]!);
        if (c != 0) return c;
        return a.displayName.compareTo(b.displayName);
      });
    return list.take(limit).toList();
  }

  static double _tokenScore(String qtok, List<String> toks) {
    for (final t in toks) {
      if (t == qtok) return 2.0;
    }
    for (final t in toks) {
      if (t.startsWith(qtok)) return 1.6;
    }
    for (final t in toks) {
      if (t.contains(qtok)) return 1.3;
    }
    if (qtok.length >= 4) {
      for (final t in toks) {
        if (t.length >= 3 && _close(t, qtok)) return 1.0;
      }
    }
    return 0;
  }

  void _buildSearchIndex() {
    _index
      ..clear()
      ..addAll(indexMapPure(persons));
  }

  /// نسخهٔ خالص ایندکس جستجو — قابل اجرا در isolate
  static Map<String, _SearchEntry> indexMapPure(Map<String, Person> persons) {
    final out = <String, _SearchEntry>{};
    for (final p in persons.values) {
      final father = p.fatherId.isNotEmpty ? persons[p.fatherId] : null;
      final ownParts = [
        p.name,
        p.given,
        p.nickname,
        p.surnameNow,
        p.surnameAtBirth,
      ].where((x) => x.isNotEmpty).join(' ');
      final ownToks = ownParts
          .split(RegExp(r'\s+'))
          .map((x) => normKey(x))
          .where((x) => x.length >= 2)
          .toList();
      final relParts = [
        father?.name ?? '',
        p.partnerName,
      ].where((x) => x.isNotEmpty).join(' ');
      final relToks = relParts
          .split(RegExp(r'\s+'))
          .map((x) => normKey(x))
          .where((x) => x.length >= 2)
          .toList();
      out[p.id] = _SearchEntry(
        normKey(p.name),
        normKey(p.given),
        ownToks,
        relToks,
        normKey(ownParts),
      );
    }
    return out;
  }

  static bool _close(String a, String b) {
    if (a == b) return true;
    if ((a.length - b.length).abs() > 1) return false;
    var i = 0, j = 0, diff = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        i++;
        j++;
      } else {
        diff++;
        if (diff > 1) return false;
        if (a.length > b.length) {
          i++;
        } else if (b.length > a.length) {
          j++;
        } else {
          i++;
          j++;
        }
      }
    }
    diff += (a.length - i) + (b.length - j);
    return diff <= 1;
  }

  List<String> childrenIds(String id) => children[id] ?? const [];

  /// Relationship predicates used by the chart. Keep the edge source tied to
  /// the person's stored parent/partner IDs; a shared row or visual proximity
  /// must never be treated as a family relationship.
  bool isParentOf(String parentId, String childId) {
    if (parentId.isEmpty || childId.isEmpty || parentId == childId) {
      return false;
    }
    final child = byId(childId);
    return child != null &&
        (child.fatherId == parentId || child.motherId == parentId);
  }

  List<String> sharedParentIds(String firstId, String secondId) {
    final first = byId(firstId);
    final second = byId(secondId);
    if (first == null || second == null || firstId == secondId) {
      return const [];
    }
    final firstParents = <String>{first.fatherId, first.motherId}..remove('');
    final secondParents = <String>{second.fatherId, second.motherId}
      ..remove('');
    return firstParents.intersection(secondParents).toList();
  }

  bool areSiblings(String firstId, String secondId) =>
      sharedParentIds(firstId, secondId).isNotEmpty;

  /// Some older records only store a partner link on one side.
  bool arePartners(String firstId, String secondId) {
    if (firstId.isEmpty || secondId.isEmpty || firstId == secondId) {
      return false;
    }
    final first = byId(firstId);
    final second = byId(secondId);
    return first?.partnerId == secondId || second?.partnerId == firstId;
  }

  String? partnerIdOf(String personId) {
    final person = byId(personId);
    if (person == null) return null;
    if (person.partnerId.isNotEmpty && byId(person.partnerId) != null) {
      return person.partnerId;
    }
    for (final candidate in persons.values) {
      if (candidate.partnerId == personId) return candidate.id;
    }
    return null;
  }

  List<String> siblingsIds(String id) {
    final p = byId(id);
    if (p == null) return [];
    final set = <String>{};
    for (final par in [p.fatherId, p.motherId]) {
      if (par.isEmpty) continue;
      for (final c in childrenIds(par)) {
        if (c != id) set.add(c);
      }
    }
    return set.toList();
  }

  int bloodCount(String anchorId) {
    if (anchorId.isEmpty || !persons.containsKey(anchorId)) return 0;
    final seen = <String>{anchorId};
    final q = <String>[anchorId];
    while (q.isNotEmpty) {
      final cur = q.removeAt(0);
      for (final ch in childrenIds(cur)) {
        if (seen.add(ch)) q.add(ch);
      }
    }
    return seen.length;
  }

  int memberCount(int clanId) {
    for (final c in clans) {
      if (c.id == clanId && c.anchor.isNotEmpty) {
        final n = bloodCount(c.anchor);
        if (n > 0) return n;
      }
    }
    var n = 0;
    for (final p in persons.values) {
      if (p.subClanId == clanId) n++;
    }
    return n;
  }

  SubClan? clanById(int id) {
    for (final c in clans) {
      if (c.id == id) return c;
    }
    return null;
  }
}

String normKey(String s) {
  var out = s;
  const ar = {
    'ي': 'ی',
    'ى': 'ی',
    'ك': 'ک',
    'ة': 'ه',
    'ؤ': 'و',
    'إ': 'ا',
    'أ': 'ا',
    'ٱ': 'ا',
    'آ': 'ا',
    'ئ': 'ی',
  };
  ar.forEach((k, v) => out = out.replaceAll(k, v));
  final sb = StringBuffer();
  for (final rune in out.runes) {
    if (rune >= 0x064B && rune <= 0x065F) continue;
    if (rune == 0x0670) continue;
    if (rune == 0x200c || rune == 0x200e || rune == 0x200f) continue;
    sb.writeCharCode(rune);
  }
  out = sb.toString().toLowerCase();
  out = out.replaceAll(RegExp(r'[()\[\]{}،,._\-*/\\|~+=<>@#$%^&!?;:]'), ' ');
  out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
  return out.replaceAll(' ', '');
}
