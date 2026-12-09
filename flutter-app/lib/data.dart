import 'dart:convert';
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
  final int? subClanId, rootDistance;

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
  'حاج', 'حاجی', 'حاجیه', 'مام', 'ماما', 'وستا', 'میر', 'میرزا',
  'خان', 'خانم', 'بیگم', 'بگ', 'آغا', 'آقا', 'شیخ', 'ملا', 'مولانا',
  'سید', 'سیده', 'بابا', 'دکتر', 'مهندس', 'استاد', 'شازاده', 'سردار',
};

String shortName(String full) {
  final parts =
      full.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  final kept = parts.where((p) => !titleWords.contains(p)).toList();
  if (kept.isEmpty) return full;
  return kept.length <= 2 ? kept.join(' ') : kept.sublist(0, 2).join(' ');
}

class AppData {
  AppData._();
  static final AppData instance = AppData._();

  late Map<String, Person> persons;
  late Map<String, List<String>> children;
  late List<SubClan> clans;
  late List<Map<String, dynamic>> events;
  bool loaded = false;

  Future<void> load(String passphrase) async {
    Uint8List? gz;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/data.enc');
      if (await f.exists()) {
        gz = await decryptBundle(await f.readAsBytes(), passphrase);
      }
    } catch (_) {}
    gz ??= await _loadBundled(passphrase);
    if (gz == null) {
      throw Exception('decrypt-failed');
    }
    _populate(gz);
  }

  Future<Uint8List?> _loadBundled(String passphrase) async {
    final bytes =
        (await rootBundle.load('assets/data.enc')).buffer.asUint8List();
    return decryptBundle(bytes, passphrase);
  }

  Future<bool> swapData(Uint8List encBlob) async {
    final passphrase = _passphrase;
    if (passphrase == null) return false;
    final gz = await decryptBundle(encBlob, passphrase);
    if (gz == null) return false;
    try {
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/data.enc').writeAsBytes(encBlob);
      _populate(gz);
      return true;
    } catch (_) {
      return false;
    }
  }

  String? _passphrase;
  Uint8List? lastGz;
  void setPassphrase(String p) => _passphrase = p;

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

  void _populate(Uint8List gz) {
    lastGz = gz;
    final map = jsonDecode(utf8.decode(gzip.decode(gz))) as Map<String, dynamic>;
    persons = {};
    for (final p in map['persons'] as List) {
      final per = Person.fromJson(p as Map<String, dynamic>);
      persons[per.id] = per;
    }
    children = {};
    for (final per in persons.values) {
      if (per.fatherId.isNotEmpty) {
        children.putIfAbsent(per.fatherId, () => []).add(per.id);
      }
      if (per.motherId.isNotEmpty) {
        children.putIfAbsent(per.motherId, () => []).add(per.id);
      }
    }
    clans = (map['clans'] as List)
        .map((c) => SubClan.fromJson(c as Map<String, dynamic>))
        .toList();
    events = (map['events'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    loaded = true;
  }

  Person? byId(String id) => persons[id];

  int feVersion = 0;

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
    _computeDerived();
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
        final raw = utf8.encode(jsonEncode(map));
        final gz = gzip.encode(raw);
        final enc = await encryptBundle(Uint8List.fromList(gz), pass);
        final dir = await getApplicationDocumentsDirectory();
        await File('${dir.path}/data.enc').writeAsBytes(enc);
        return true;
      } catch (_) {
        return true;
      }
    }
    return true;
  }

  void _computeDerived() {
    final anchors = <String, int>{};
    for (final c in clans) {
      if (c.anchor.isNotEmpty) anchors[c.anchor] = c.id;
    }
    final subOf = <String, int?>{};
    final dist = <String, int?>{};

    void bfs(String source, void Function(String, int) visit) {
      final q = <List<dynamic>>[[source, 0]];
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
    if (persons.containsKey('START')) {
      bfs('START', (id, d) {
        if (!dist.containsKey(id)) dist[id] = d;
      });
    }
    final updated = <String, Person>{};
    for (final p in persons.values) {
      final sc = subOf[p.id] ?? (p.id == 'START' ? anchors['START'] : null);
      final rd = dist[p.id];
      if (p.subClanId == sc && p.rootDistance == rd) {
        updated[p.id] = p;
      } else {
        updated[p.id] = Person(
          id: p.id,
          name: p.name,
          given: p.given,
          surnameNow: p.surnameNow,
          surnameAtBirth: p.surnameAtBirth,
          nickname: p.nickname,
          gender: p.gender,
          deceased: p.deceased,
          fatherId: p.fatherId,
          motherId: p.motherId,
          partnerId: p.partnerId,
          partnerName: p.partnerName,
          birthYear: p.birthYear,
          birthPlace: p.birthPlace,
          bio: p.bio,
          mobile: p.mobile,
          address: p.address,
          profession: p.profession,
          subClanId: sc,
          rootDistance: rd,
        );
      }
    }
    persons = updated;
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
    final query = normKey(q);
    if (query.isEmpty) return [];
    final qToks = q
        .replaceAll(RegExp(r'[()\[\]{}،,._\-*/\\|~+=<>@#$%^&!?;:]'), ' ')
        .split(RegExp(r'\s+'))
        .map((x) => normKey(x))
        .where((x) => x.isNotEmpty)
        .toList();
    final scored = <Person, int>{};
    for (final p in persons.values) {
      var score = 0;
      final nameKey = normKey(p.name);
      final givenKey = normKey(p.given);
      final fullKey = nameKey +
          normKey(p.surnameAtBirth) +
          normKey(p.nickname) +
          normKey(p.surnameNow);
      if (nameKey == query) {
        score = 100;
      } else if (nameKey.startsWith(query) || givenKey.startsWith(query)) {
        score = 80;
      } else if (fullKey.contains(query)) {
        score = 60;
      } else if (qToks.isNotEmpty) {
        var matched = 0;
        for (final t in qToks) {
          var hit = false;
          for (final src in [nameKey, givenKey, normKey(p.surnameAtBirth), normKey(p.nickname)]) {
            if (src.contains(t)) hit = true;
          }
          final father =
              p.fatherId.isNotEmpty ? byId(p.fatherId) : null;
          if (!hit && father != null && normKey(father.name).contains(t)) {
            hit = true;
          }
          if (!hit && normKey(p.partnerName).contains(t)) hit = true;
          if (hit) matched++;
        }
        if (matched == qToks.length) {
          score = 55;
        } else if (matched > 0) {
          score = 20 + matched * 10;
        }
      }
      if (score == 0 && qToks.length == 1 && qToks[0].length >= 4) {
        final nameToks = normKey(p.name).split(' ').where((x) => x.length >= 3);
        for (final nt in nameToks) {
          if (_close(nt, qToks[0])) {
            score = 25;
            break;
          }
        }
      }
      if (score > 0) scored[p] = score;
    }
    final list = scored.keys.toList()
      ..sort((a, b) {
        final c = scored[b]!.compareTo(scored[a]!);
        if (c != 0) return c;
        return a.displayName.compareTo(b.displayName);
      });
    return list.take(limit).toList();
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

  int memberCount(int clanId) {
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
    'ي': 'ی', 'ى': 'ی', 'ك': 'ک', 'ة': 'ه', 'ؤ': 'و',
    'إ': 'ا', 'أ': 'ا', 'ٱ': 'ا', 'آ': 'ا', 'ئ': 'ی',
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
