import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'data.dart';
import 'crypto.dart';

class FamilyEchoConfig {
  final String familyId, personId, key;
  FamilyEchoConfig(this.familyId, this.personId, this.key);

  static Future<FamilyEchoConfig?> fromEncrypted(
      String b64, String passphrase) async {
    try {
      final blob = base64.decode(b64);
      final clear = await decryptBundle(Uint8List.fromList(blob), passphrase);
      if (clear == null) return null;
      final j = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
      final f = (j['f'] ?? '') as String;
      final p = (j['p'] ?? '') as String;
      final c = (j['c'] ?? '') as String;
      if (f.isEmpty || c.isEmpty) return null;
      return FamilyEchoConfig(f, p, c);
    } catch (_) {
      return null;
    }
  }

  static Future<String> encryptConfig(
      String f, String p, String c, String passphrase) async {
    final clear = utf8.encode(jsonEncode({'f': f, 'p': p, 'c': c}));
    final enc = await encryptBundle(Uint8List.fromList(clear), passphrase);
    return base64.encode(enc);
  }
}

class FamilyEchoSync {
  static final ValueNotifier<String> status = ValueNotifier('');

  static Future<int?> fetchVersion(FamilyEchoConfig cfg) async {
    final res = await _readFamily(cfg);
    return res == null ? null : (res['v'] as num).toInt();
  }

  static Future<Map<String, dynamic>?> _readFamily(FamilyEchoConfig cfg,
      {int retries = 2}) async {
    // برخی شبکه‌ها زیردامنهٔ www را مسدود یا کند می‌کنند؛ میزبان جایگزین
    // (بدون www) امتحان می‌شود تا اتصال به سایت از دست نرود.
    const hosts = ['www.familyecho.com', 'familyecho.com'];
    for (var attempt = 0; attempt <= retries; attempt++) {
      HttpClient? client;
      try {
        client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
        final ts = DateTime.now().millisecondsSinceEpoch;
        final host = hosts[attempt % hosts.length];
        final uri = Uri.parse(
            'https://$host/ap/ap_family_read.php?f=${cfg.familyId}&i=&p=${cfg.personId}&c=${cfg.key}&s=&_=$ts');
        final req = await client.postUrl(uri);
        req.headers.set('User-Agent', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)');
        final resp = await req.close().timeout(const Duration(seconds: 30));
        if (resp.statusCode != 200) {
          client.close();
          continue;
        }
        final bytes = <int>[];
        // جریان قطع‌شده نباید همگام‌سازی را برای همیشه نگه دارد؛
        // سقف کلی هم دارد تا جریانِ چکه‌کن (هر چند ثانیه یک بایت)
        // که هرگز قطع نمی‌شود، دانلود را بی‌نهایت طول ندهد.
        final sw = Stopwatch()..start();
        await for (final chunk in resp.timeout(const Duration(seconds: 30))) {
          if (sw.elapsed > const Duration(seconds: 150)) {
            throw Exception('family read timeout');
          }
          bytes.addAll(chunk);
        }
        client.close();
        final body = utf8.decode(bytes);
        final j = jsonDecode(body) as Map<String, dynamic>;
        if (j['ok'] == true && j['t'] is String) return j;
        return null;
      } catch (_) {
        client?.close();
        if (attempt == retries) return null;
        await Future.delayed(const Duration(seconds: 2));
      }
    }
    return null;
  }

  static Future<bool> sync(AppData data, FamilyEchoConfig cfg,
      {String? passphrase}) async {
    final res = await _readFamily(cfg);
    if (res == null) return false;
    final version = (res['v'] as num).toInt();
    final persons = parseScript(res['t'] as String);
    if (persons.length < 1000) return false;
    final ok = await data.replacePersons(persons, version: version, passphrase: passphrase);
    return ok;
  }

  static Map<String, Person> parseScript(String t) {
    final recs = <String, Map<String, String>>{};
    for (final line in t.split('\n')) {
      if (line.isEmpty || line.codeUnitAt(0) != 0x69) continue;
      final parts = line.split('\t');
      final pid = parts[0].substring(1);
      if (pid.isEmpty) continue;
      final rec = recs.putIfAbsent(pid, () => <String, String>{});
      for (var i = 1; i < parts.length; i++) {
        final tok = parts[i];
        if (tok.isEmpty) continue;
        if (tok == 'gm' || tok == 'gf' || tok == 'go') {
          rec['g'] = tok.substring(1);
        } else if (tok == 'z0' || tok == 'z1') {
          rec['z'] = tok.substring(1);
        } else if (tok == 'x') {
          rec['x'] = '';
        } else if (tok.startsWith('^')) {
          continue;
        } else if (tok.startsWith('G')) {
          continue;
        } else if (tok.startsWith('O')) {
          continue;
        } else {
          rec[tok.substring(0, 1)] = tok.substring(1);
        }
      }
    }

    final persons = <String, Person>{};
    for (final e in recs.entries) {
      if (e.value.containsKey('x')) continue;
      final r = e.value;
      final given = r['p'] ?? '';
      final surnameNow = r['l'] ?? '';
      final name = ('$given $surnameNow').trim();
      final b = r['b'] ?? '';
      persons[e.key] = Person(
        id: e.key,
        name: name,
        given: given,
        surnameNow: surnameNow,
        surnameAtBirth: r['q'] ?? '',
        nickname: r['N'] ?? '',
        gender: {'m': 'Male', 'f': 'Female', 'o': 'Other'}[r['g']] ?? '',
        deceased: r['z'] == '1',
        fatherId: r['f'] ?? '',
        motherId: r['m'] ?? '',
        partnerId: r['s'] ?? '',
        partnerName: '',
        birthYear: b.length >= 4 ? b.substring(0, 4) : '',
        birthPlace: r['v'] ?? '',
        bio: r['o'] ?? '',
        mobile: r['u'] ?? '',
        address: r['a'] ?? '',
        profession: r['j'] ?? '',
      );
    }

    for (final p in persons.values) {
      if (p.partnerId.isNotEmpty && persons[p.partnerId] != null) {
        persons[p.id] = _withPartner(p, persons[p.partnerId]!.displayName);
      }
    }

    _fixSwaps(persons);
    return persons;
  }

  static Person _withPartner(Person p, String partnerName) {
    return Person(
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
      partnerName: partnerName,
      birthYear: p.birthYear,
      birthPlace: p.birthPlace,
      bio: p.bio,
      mobile: p.mobile,
      address: p.address,
      profession: p.profession,
      subClanId: p.subClanId,
      rootDistance: p.rootDistance,
    );
  }

  static void _fixSwaps(Map<String, Person> persons) {
    String genderOf(String id) => persons[id]?.gender ?? '';
    String nameOf(String id) => persons[id]?.name ?? '';
    final maleName =
        RegExp(r'(بگ|خان|آغا|آقا|سلطان|میرزا|شیخ|حاج)');
    final femaleName = RegExp(r'(خانم|بیگم|بانو)');
    final fixes = <String>[];
    for (final p in persons.values) {
      final mg = genderOf(p.motherId);
      final fg = genderOf(p.fatherId);
      final mn = nameOf(p.motherId);
      final fn = nameOf(p.fatherId);
      if (p.motherId.isNotEmpty &&
          p.fatherId.isNotEmpty &&
          ((mg == 'Male' && fg == 'Female') ||
              (maleName.hasMatch(mn) &&
                  !femaleName.hasMatch(mn) &&
                  femaleName.hasMatch(fn)))) {
        fixes.add(p.id);
      } else if (p.motherId.isNotEmpty &&
          p.fatherId.isEmpty &&
          (mg == 'Male' ||
              (maleName.hasMatch(mn) && !femaleName.hasMatch(mn)))) {
        fixes.add('${p.id}|move');
      }
    }
    for (final f in fixes) {
      final move = f.endsWith('|move');
      final id = move ? f.substring(0, f.length - 5) : f;
      final p = persons[id]!;
      if (move) {
        persons[id] = _replace(p, fatherId: p.motherId, motherId: '');
      } else {
        persons[id] =
            _replace(p, fatherId: p.motherId, motherId: p.fatherId);
      }
    }
  }

  static Person _replace(Person p,
      {String? fatherId, String? motherId, String? partnerName}) {
    return Person(
      id: p.id,
      name: p.name,
      given: p.given,
      surnameNow: p.surnameNow,
      surnameAtBirth: p.surnameAtBirth,
      nickname: p.nickname,
      gender: p.gender,
      deceased: p.deceased,
      fatherId: fatherId ?? p.fatherId,
      motherId: motherId ?? p.motherId,
      partnerId: p.partnerId,
      partnerName: partnerName ?? p.partnerName,
      birthYear: p.birthYear,
      birthPlace: p.birthPlace,
      bio: p.bio,
      mobile: p.mobile,
      address: p.address,
      profession: p.profession,
      subClanId: p.subClanId,
      rootDistance: p.rootDistance,
    );
  }
}
