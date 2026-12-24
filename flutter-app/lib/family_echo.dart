import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'app_secret.dart';
import 'chat_transport.dart';
import 'data.dart';
import 'crypto.dart';
import 'package:http/http.dart' as http;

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
  static String lastError = '';

  static Future<int?> fetchVersion(FamilyEchoConfig cfg, {int retries = 2}) async {
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      lastError = 'no_api_base';
      return null;
    }
    for (var attempt = 0; attempt <= retries; attempt++) {
      try {
        // فقط استعلام فوق‌سبک نسخه (~99 بایت) — هرگز کل شجره‌نامه (3MB)
        // صرفاً برای چک‌کردن نسخه دانلود نمی‌شود تا روی VPN/اینترنت ضعیف تایم‌اوت نخورد.
        final resp = await http
            .get(Uri.parse('$apiBase/tree/version'))
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200) {
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          if (j['ok'] == true && j['v'] is num) {
            lastError = '';
            return (j['v'] as num).toInt();
          }
          lastError = 'server_cache_empty';
        } else {
          lastError = 'http_${resp.statusCode}';
        }
      } catch (_) {
        lastError = 'network_timeout';
      }
      if (attempt < retries) {
        await Future.delayed(const Duration(seconds: 2));
      }
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _readFamily(FamilyEchoConfig cfg,
      {int retries = 2, int? knownVersion}) async {
    // فقط از طریق سرور خودمان: سرور هر ۱۵ دقیقه از سایت می‌گیرد و کش
    // می‌کند؛ برنامه فقط در صورت تغییر نسخه (`?v=...`) دادهٔ جدید می‌گیرد.
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      lastError = 'no_api_base';
      return null;
    }
    for (var attempt = 0; attempt <= retries; attempt++) {
      try {
        final q = knownVersion != null && knownVersion > 0
            ? '?v=$knownVersion'
            : '';
        final resp = await http
            .get(Uri.parse('$apiBase/tree$q'))
            .timeout(const Duration(seconds: 60));
        if (resp.statusCode == 304) {
          lastError = '';
          return {'ok': true, 'unchanged': true, 'v': knownVersion ?? 0};
        }
        if (resp.statusCode == 200) {
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          if (j['unchanged'] == true) {
            lastError = '';
            return j;
          }
          if (j['ok'] == true && j['t'] is String) {
            lastError = '';
            return j;
          }
          lastError = 'invalid_payload';
        } else {
          lastError = 'http_${resp.statusCode}';
        }
        // پاسخ نامعتبر/خطای موقت — تلاش دوباره
      } catch (_) {
        // خطای شبکه/تایم‌اوت — تلاش دوباره
        lastError = 'network_timeout';
      }
      if (attempt < retries) {
        await Future.delayed(const Duration(seconds: 2));
      }
    }
    return null;
  }

  /// پیکربندی (f/p/c) را به سرور خودمان می‌فرستد تا سرور خودش هر ۱۵ دقیقه
  /// از سایت بگیرد و کش کند — برنامه دیگر لازم نیست به سایت وصل شود.
  static Future<void> pushConfig(FamilyEchoConfig cfg) async {
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase == null) return;
      await http
          .post(Uri.parse('$apiBase/tree/config'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'f': cfg.familyId,
                'p': cfg.personId,
                'c': cfg.key,
                'token': kAppSecret,
              }))
          .timeout(const Duration(seconds: 15));
    } catch (_) {}
  }

  static Future<bool> sync(AppData data, FamilyEchoConfig cfg,
      {String? passphrase}) async {
    // ابتدا نسخهٔ فعلی روی گوشی را به سرور می‌فرستیم؛ فقط در صورت تغییر
    // واقعی نسخه، بدنهٔ جدید دانلود و جایگزین می‌شود (حداقل فشار روی سرور).
    final res = await _readFamily(cfg, knownVersion: data.feVersion);
    if (res == null) return false;
    if (res['unchanged'] == true) return true;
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
