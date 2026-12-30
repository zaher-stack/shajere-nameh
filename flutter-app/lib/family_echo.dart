import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'app_secret.dart';
import 'chat_transport.dart';
import 'data.dart';
import 'crypto.dart';
import 'tree_resume.dart';
import 'package:http/http.dart' as http;
import 'net_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class TreeSyncResult {
  final bool ok;
  final String mode; // unchanged | delta | full | error
  final int version;
  final int changes;
  final String error;

  const TreeSyncResult({
    required this.ok,
    required this.mode,
    required this.version,
    this.changes = 0,
    this.error = '',
  });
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
        final resp = await Net.client.get(Uri.parse('$apiBase/tree/version'))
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

  static Future<Map<String, dynamic>?> _readFamily(FamilyEchoConfig? cfg,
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
        final resp = await Net.client.get(Uri.parse('$apiBase/tree$q'))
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

  /// مسیر بازیابی کامل شجره‌نامه وقتی درخواست دلتا با timeout کوتاه
  /// (یا خطای شبکه) شکست می‌خورد. ابتدا تکه‌تکه با timeout طولانی و بعد
  /// مسیر کامل یک‌جا با timeout ۹۰ ثانیه تلاش می‌شود تا روی شبکه‌های
  /// کند ناموفق نماند و نشانگر «ارتباط با سرور شجره‌نامه برقرار نشد»
  /// گمراه‌کننده نباشد.
  static Future<Map<String, dynamic>?> _readFamilyFullFallback(
      {required int since}) async {
    // ۱) تکه‌تکه (هر تکه timeout ۲۵ ثانیه دارد — روی شبکه‌های کند مناسب است)
    final chunked = await _readFamilyChunked();
    if (chunked != null) return chunked;
    // ۲) مسیر کامل یک‌جا با timeout طولانی
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      lastError = 'no_api_base';
      return null;
    }
    final q = since > 0 ? '?v=$since' : '';
    try {
      final resp = await Net.client.get(Uri.parse('$apiBase/tree$q'))
          .timeout(const Duration(seconds: 90));
      if (resp.statusCode == 304) {
        lastError = '';
        return {'ok': true, 'unchanged': true, 'v': since};
      }
      if (resp.statusCode == 200) {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        if (j['ok'] == true && j['t'] is String) {
          lastError = '';
          return j;
        }
        lastError = 'invalid_payload';
      } else {
        lastError = 'http_${resp.statusCode}';
      }
    } catch (_) {
      lastError = 'network_timeout';
    }
    return null;
  }

  // دانلود تکه‌ای کاملِ شجره‌نامه با قابلیت ادامه (resume) در حافظه.
  // پیشرفت بین تلاش‌های همگام‌سازی نگه داشته می‌شود تا قطع یک تکه روی VPN ضعیف،
  // کل دانلود چند مگابایتی را از صفر شروع نکند.
  static int _resumeV = 0;
  static int _resumeTotal = 0;
  static final BytesBuilder _resumeData = BytesBuilder();
  static final http.Client _chunkClient = http.Client();

  static const int _chunkLen = 32768;

  static void _resetResume([int v = 0]) {
    _resumeV = v;
    _resumeTotal = 0;
    _resumeData.clear();
  }

  static Future<Map<String, dynamic>?> _fetchChunk(
      String apiBase, int offset) async {
    for (var attempt = 0; attempt < 8; attempt++) {
      try {
        final resp = await _chunkClient
            .get(Uri.parse('$apiBase/tree/chunk?offset=$offset&len=$_chunkLen'))
            .timeout(const Duration(seconds: 25));
        if (resp.statusCode == 200) {
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          if (j['ok'] == true && j['data'] is String) return j;
          lastError = 'invalid_chunk';
        } else if (resp.statusCode == 404) {
          lastError = 'chunk_unsupported';
          return null;
        } else {
          lastError = 'http_${resp.statusCode}';
        }
      } catch (_) {
        lastError = 'network_timeout';
      }
      await Future.delayed(Duration(seconds: attempt + 1));
    }
    return null;
  }

  static Future<void> _persistResume(String? passphrase) async {
    if (passphrase == null || _resumeV <= 0 || _resumeData.length == 0) return;
    try {
      final bd = ByteData(16);
      bd.setInt64(0, _resumeV);
      bd.setInt64(8, _resumeTotal);
      final payload = Uint8List.fromList(
          <int>[...bd.buffer.asUint8List(), ..._resumeData.toBytes()]);
      await saveTreeResume(payload, passphrase);
    } catch (_) {}
  }

  /// دانلود کامل شجره‌نامه به‌صورت تکه‌تکه؛ در صورت قطع، از همان‌جا ادامه می‌دهد.
  /// اگر سرور endpoint تکه‌ای نداشته باشد null برمی‌گرداند تا caller به روش کامل برگردد.
  static Future<Map<String, dynamic>?> _readFamilyChunked({String? passphrase}) async {
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      lastError = 'no_api_base';
      return null;
    }
    // بازیابی پیشرفت دانلود از دیسک (بسته‌شدن برنامه روی VPN ضعیف نباید دانلود را صفر کند)
    if (_resumeV == 0 && passphrase != null) {
      try {
        final saved = await loadTreeResume(passphrase);
        if (saved != null && saved.length > 16) {
          final bd = ByteData.sublistView(saved, 0, 16);
          final sv = bd.getInt64(0);
          final st = bd.getInt64(8);
          final sdata = saved.sublist(16);
          if (sv > 0 && st > 0 && sdata.isNotEmpty && sdata.length <= st) {
            _resumeV = sv;
            _resumeTotal = st;
            _resumeData.add(sdata);
          }
        }
      } catch (_) {
        _resetResume();
      }
    }
    var iterations = 0;
    var lastPersistLen = _resumeData.length;
    while (iterations++ < 1200) {
      if (_resumeV > 0 &&
          _resumeTotal > 0 &&
          _resumeData.length >= _resumeTotal) {
        final v = _resumeV;
        final t = utf8.decode(_resumeData.takeBytes());
        await clearTreeResume();
        _resetResume();
        lastError = '';
        return {'ok': true, 'v': v, 't': t};
      }
      final offset = _resumeData.length;
      // دانلود موازی با پنجرهٔ ۴ تکه‌ای: روی VPN ضعیف (مثل Lantern روی PC)
      // دانلود کاملاً ترتیبی تکه‌تکه خیلی طول می‌کشد و برنامه مدت‌ها روی
      // «در حال دریافت…» با دادهٔ کهنهٔ کش می‌ماند. تکه‌ها هم‌زمان گرفته
      // می‌شوند ولی فقط به‌ترتیب به ادامهٔ دانلود اضافه می‌شوند تا مسیر
      // ادامه (resume) و کنترل نسخهٔ سرور دقیقاً مثل قبل سالم بماند.
      var window = 1;
      if (_resumeTotal > offset) {
        final chunksLeft =
            ((_resumeTotal - offset) + _chunkLen - 1) ~/ _chunkLen;
        window = chunksLeft < 4 ? chunksLeft : 4;
      }
      final results =
          await Future.wait(List<Future<Map<String, dynamic>?>>.generate(
              window, (i) => _fetchChunk(apiBase, offset + i * _chunkLen)));
      var restarted = false;
      for (final chunk in results) {
        if (chunk == null) {
          await _persistResume(passphrase);
          return null; // پیشرفت نگه داشته می‌شود؛ تلاش بعدی ادامه می‌دهد
        }
        final vNum = chunk['v'];
        final v = vNum is num ? vNum.toInt() : 0;
        if (v <= 0) {
          lastError = 'invalid_chunk';
          await _persistResume(passphrase);
          return null;
        }
        if (_resumeV == 0) {
          _resetResume(v);
          lastPersistLen = 0;
        } else if (v != _resumeV) {
          // نسخه سرور وسط دانلود عوض شد؛ از صفر با نسخه جدید شروع می‌کنیم
          await clearTreeResume();
          _resetResume(v);
          lastPersistLen = 0;
          restarted = true;
          break;
        }
        final totalNum = chunk['total'];
        final total = totalNum is num ? totalNum.toInt() : 0;
        if (total > 0) _resumeTotal = total;
        final List<int> bytes;
        try {
          bytes = base64.decode(chunk['data'] as String);
        } catch (_) {
          lastError = 'invalid_chunk';
          await _persistResume(passphrase);
          return null;
        }
        if (bytes.isEmpty && _resumeData.length < _resumeTotal) {
          lastError = 'invalid_chunk';
          await _persistResume(passphrase);
          return null;
        }
        _resumeData.add(bytes);
        if (_resumeData.length - lastPersistLen >= 32 * _chunkLen) {
          await _persistResume(passphrase);
          lastPersistLen = _resumeData.length;
        }
        if (chunk['done'] == true ||
            (_resumeTotal > 0 && _resumeData.length >= _resumeTotal)) {
          final t = utf8.decode(_resumeData.takeBytes());
          await clearTreeResume();
          _resetResume();
          lastError = '';
          return {'ok': true, 'v': v, 't': t};
        }
      }
      if (restarted) continue;
    }
    lastError = 'chunk_too_many';
    return null;
  }

  /// پیکربندی (f/p/c) را به سرور خودمان می‌فرستد تا سرور خودش هر ۱۵ دقیقه
  /// از سایت بگیرد و کش کند — برنامه دیگر لازم نیست به سایت وصل شود.
  static Future<void> pushConfig(FamilyEchoConfig cfg) async {
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase == null) return;
      // فقط وقتی config نسبت به دفعهٔ قبل عوض شده به سرور بفرست (هر checkAll
      // یک POST config و یک refresh سروری می‌ساخت)؛ اثر انگشت FNV روی f|p|c
      final fpRaw = '${cfg.familyId}|${cfg.personId}|${cfg.key}';
      // هش ۳۱بیتی: literal شصت‌وچهاربیتی در کامپایل وب (dart2js) خطاست
      var h = 5381;
      for (final u in fpRaw.codeUnits) {
        h = ((h * 33) + u) & 0x7fffffff;
      }
      final fp = h.toRadixString(16);
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString('fe_cfg_hash') == fp) return;
      await Net.client.post(Uri.parse('$apiBase/tree/config'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'f': cfg.familyId,
                'p': cfg.personId,
                'c': cfg.key,
                'token': kAppSecret,
              }))
          .timeout(const Duration(seconds: 15));
      await prefs.setString('fe_cfg_hash', fp);
    } catch (_) {}
  }

  /// همگام‌سازی مستقیم و تفاضلی با سرور خودمان (`/api/tree/delta?since=...`).
  /// اگر نسخه تغییری نکرده باشد فقط ~۶۵ بایت برمی‌گردد؛
  /// اگر تغییر کرده باشد فقط افراد اضافه‌شده/ویرایش‌شده/حذف‌شده دانلود می‌شوند.
  static Future<TreeSyncResult> syncDeltaDirect(
    AppData data, {
    int? knownVersion,
    String? passphrase,
    int retries = 1,
  }) async {
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      lastError = 'no_api_base';
      return const TreeSyncResult(ok: false, mode: 'error', version: 0, error: 'no_api_base');
    }
    final since = knownVersion ?? data.feVersion;
    Map<String, dynamic>? payload;
    for (var attempt = 0; attempt <= retries; attempt++) {
      try {
        // بدون هدر Cache-Control روی درخواست (non-simple = preflight اجباری) و
        // بدون cache-buster روی URL (URL ثابت می‌ماند تا کش preflight مرورگر با
        // Max-Age کار کند)؛ سرور روی delta خودش no-store می‌فرستد پس پاسخ کش نمی‌شود
        final resp = await Net.client.get(
              Uri.parse('$apiBase/tree/delta?since=$since'),
            )
            .timeout(const Duration(seconds: 30));
        if (resp.statusCode == 200) {
          payload = jsonDecode(resp.body) as Map<String, dynamic>;
          break;
        }
        lastError = 'http_${resp.statusCode}';
      } catch (_) {
        lastError = 'network_timeout';
      }
      if (attempt < retries) {
        await Future.delayed(const Duration(milliseconds: 900));
      }
    }
    if (payload == null || payload['ok'] != true) {
      // دلتا ناموفق بود ( تایم‌اوت شبکه یا خطای سرور ): قبل از گزارش «قطع»،
      // مسیر کامل /api/tree را با timeout طولانی‌تر امتحان کن تا روی شبکه‌های
      // کند (مثل Stockholm → سرور ایران) با timeout کوتاهِ دلتا ناموفق نماند.
      final fullFallback = await _readFamilyFullFallback(since: since);
      if (fullFallback != null) {
        payload = fullFallback;
      } else {
        final err = payload?['error']?.toString() ?? lastError;
        lastError = err.isEmpty ? 'network_timeout' : err;
        return TreeSyncResult(ok: false, mode: 'error', version: 0, error: lastError);
      }
    }

    final mode = payload['mode']?.toString() ?? '';
    final serverV = payload['v'] is num ? (payload['v'] as num).toInt() : 0;

    if (mode == 'unchanged') {
      lastError = '';
      if (serverV > 0) data.feVersion = serverV;
      return TreeSyncResult(ok: true, mode: 'unchanged', version: serverV);
    }

    if (mode == 'delta' && data.persons.length >= 1000) {
      final rawUp = payload['upserts'];
      final rawDel = payload['deletes'];
      final upserts = rawUp is Map
          ? Map<String, dynamic>.from(rawUp)
          : <String, dynamic>{};
      final deletes = rawDel is List
          ? rawDel.map((e) => e.toString()).toList()
          : <String>[];
      final ok = await data.applyTreeDelta(
        upserts: upserts,
        deletes: deletes,
        version: serverV,
        passphrase: passphrase,
      );
      if (ok) {
        lastError = '';
        return TreeSyncResult(
          ok: true,
          mode: 'delta',
          version: serverV,
          changes: upserts.length + deletes.length,
        );
      }
    }

    // fallback: فقط اگر اولین بار باشد یا زنجیره دلتا قطع شده باشد
    Map<String, dynamic>? full = await _readFamilyChunked(passphrase: passphrase);
    full ??= await _readFamily(null, knownVersion: since, retries: 1);
    if (full == null) {
      return TreeSyncResult(ok: false, mode: 'error', version: serverV, error: lastError);
    }
    if (full['unchanged'] == true) {
      lastError = '';
      if (serverV > 0) data.feVersion = serverV;
      return TreeSyncResult(ok: true, mode: 'unchanged', version: serverV);
    }
    final fv = (full['v'] as num).toInt();
    final persons = parseScript(full['t'] as String);
    if (persons.length < 1000) {
      lastError = 'invalid_payload';
      return const TreeSyncResult(ok: false, mode: 'error', version: 0, error: 'invalid_payload');
    }
    final ok = await data.replacePersons(persons, version: fv, passphrase: passphrase);
    if (!ok) {
      lastError = 'save_failed';
      return const TreeSyncResult(ok: false, mode: 'error', version: 0, error: 'save_failed');
    }
    lastError = '';
    return TreeSyncResult(ok: true, mode: 'full', version: fv, changes: persons.length);
  }

  static Future<bool> sync(AppData data, FamilyEchoConfig cfg,
      {String? passphrase}) async {
    final res = await syncDeltaDirect(data, knownVersion: data.feVersion, passphrase: passphrase);
    return res.ok;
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
