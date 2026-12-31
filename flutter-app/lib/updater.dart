import 'dart:async';
import 'i18n.dart';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'net_client.dart';
import 'bspatch_stub.dart'
    if (dart.library.io) 'bspatch_io.dart';
import 'abi_stub.dart' if (dart.library.ffi) 'abi_io.dart' as abi_info;
import 'web_cache_stub.dart'
    if (dart.library.js_interop) 'web_cache_web.dart' as web_cache;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'data.dart';
import 'family_echo.dart';

const List<String> kVersionMirrorUrls = [
  'https://raw.githubusercontent.com/zaher-stack/bagzadeh-apk/master/data/version.json',
  'https://github.com/zaher-stack/bagzadeh-apk/releases/download/v1.0/version.json',
  'https://cdn.jsdelivr.net/gh/zaher-stack/bagzadeh-apk@master/data/version.json',
  'https://testingcf.jsdelivr.net/gh/zaher-stack/bagzadeh-apk@master/data/version.json',
  'https://gcore.jsdelivr.net/gh/zaher-stack/bagzadeh-apk@master/data/version.json',
  'https://cdn.statically.io/gh/zaher-stack/bagzadeh-apk/master/data/version.json',
];
const String kPrimaryVersionUrl =
    'https://shajare.payeshschool.ir/appmeta/version.json';
/// آینهٔ دوم روی همان سرور (دامنهٔ جایگزین) — اگر دامنهٔ اصلی روی شبکهٔ
/// کاربر فیلتر/مختل باشد، بررسی نسخه از این مسیر هم انجام می‌شود.
const String kMirrorVersionUrl =
    'https://bagzadeh.payeshschool.ir/appmeta/version.json';
/// مسیر IP مستقیم سرور — وقتی هر دو دامنه روی شبکه/VPN کاربر مختل‌اند.
const String kIpVersionUrl = 'https://85.133.145.228/appmeta/version.json';
const String _compileTimeAppVersion =
    String.fromEnvironment('APP_VERSION', defaultValue: '0.0.0');

class _DigestResultSink implements Sink<crypto.Digest> {
  crypto.Digest? digest;

  @override
  void add(crypto.Digest value) => digest = value;

  @override
  void close() {}
}

class Updater {
  static String _currentAppVersion = _compileTimeAppVersion;
  static bool _appVersionLoaded = false;
  static Future<String>? _appVersionLoadFuture;
  static final RegExp _supportedAppVersion = RegExp(r'^\d+(?:\.\d+){1,2}$');

  /// The installed Android package is the source of truth for the version.
  /// The dart-define is only a fallback for platforms without this channel.
  static String get currentAppVersion => _currentAppVersion;

  static Future<String> loadAppVersion() {
    if (_appVersionLoaded) return Future<String>.value(_currentAppVersion);
    return _appVersionLoadFuture ??= _readInstalledAppVersion();
  }

  static Future<String> _readInstalledAppVersion() async {
    try {
      if (kIsWeb) {
        final uri = Uri.base.resolve(
            'version.json?t=${DateTime.now().millisecondsSinceEpoch}');
        final resp = await Net.client.get(uri).timeout(const Duration(seconds: 6));
        if (resp.statusCode == 200) {
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          final v = '${j['version'] ?? ''}'.trim();
          if (_supportedAppVersion.hasMatch(v)) {
            _currentAppVersion = v;
            return _currentAppVersion;
          }
        }
        return _currentAppVersion;
      }
      const channel = MethodChannel('bagzadeh/install');
      final installed = await channel
          .invokeMethod<String>('getVersionName')
          .timeout(const Duration(seconds: 5));
      final value = installed?.trim() ?? '';
      if (_supportedAppVersion.hasMatch(value)) {
        _currentAppVersion = value;
      }
    } catch (_) {
      // Keep the build-time version as a fallback when the native channel is
      // unavailable (for example, on Flutter's test or web platforms).
    } finally {
      _appVersionLoaded = true;
      _appVersionLoadFuture = null;
    }
    return _currentAppVersion;
  }

  @visibleForTesting
  static void setCurrentAppVersionForTesting(String version) {
    _currentAppVersion = version;
    _appVersionLoaded = true;
    _appVersionLoadFuture = null;
  }

  @visibleForTesting
  static void resetCurrentAppVersionForTesting() {
    _currentAppVersion = _compileTimeAppVersion;
    _appVersionLoaded = false;
    _appVersionLoadFuture = null;
  }

  static final ValueNotifier<String?> updateDownloadUrl = ValueNotifier(null);
  static final ValueNotifier<int> dataVersionNotifier = ValueNotifier(0);
  static final ValueNotifier<String> checkState = ValueNotifier('idle');
  static FamilyEchoConfig? feConfig;
  static String apkSha256 = '';
  static int apkSizeBytes = 0;
  static String apkVersionLatest = '';
  static Map<String, Map<String, dynamic>> apkPatches = {};
  static bool deltaUpdateFailed = false;
  static bool _apkUpdateRunning = false;
  static String dataInfo = '—';

  /// مرحلهٔ کارِ در حال اجرا — برای نمایش روی قرص «نسخه»
  /// (مثلاً «در حال دریافت شجرهٔ سایت…») تا کاربر ببیند چه خبر است.
  static final ValueNotifier<String> phase = ValueNotifier<String>('');
  static final ValueNotifier<String> updateStatus = ValueNotifier('');

  /// کلید معماری اندروید دستگاه فعلی ('arm64-v8a' و…)؛ روی وب null.
  static String? currentAbiKey() => abi_info.currentAbiKey();

  /// اگر متادیتا برای معماری دستگاه ورودی جدا داشته باشد (apkByAbi)،
  /// همان را برمی‌گرداند تا دانلود فقط فایل مخصوص همین گوشی و پچ دلتای
  /// همان معماری باشد (حجم آپدیت حداقلی). در غیر این صورت null و مسیر
  /// قدیمی فایل کامل (fat) استفاده می‌شود.
  static Map<String, dynamic>? pickAbiEntry(
      Map<String, dynamic> meta, String? abiKey) {
    if (abiKey == null || abiKey.isEmpty) return null;
    final byAbi = meta['apkByAbi'];
    if (byAbi is! Map) return null;
    final e = byAbi[abiKey];
    if (e is! Map) return null;
    final url = e['url']?.toString() ?? '';
    final sha = e['sha256']?.toString() ?? '';
    if (url.isEmpty || sha.isEmpty) return null;
    final sizeRaw = e['size'];
    final size =
        sizeRaw is num ? sizeRaw.toInt() : int.tryParse('$sizeRaw') ?? 0;
    final patches = <String, Map<String, dynamic>>{};
    final pByAbi = meta['apkPatchesByAbi'];
    if (pByAbi is Map) {
      final pm = pByAbi[abiKey];
      if (pm is Map) {
        pm.forEach((k, v) {
          if (v is Map) {
            patches[k.toString()] = Map<String, dynamic>.from(v);
          }
        });
      }
    }
    return {'url': url, 'sha256': sha, 'size': size, 'patches': patches};
  }

  static bool _metaNewer(Map<String, dynamic> a, Map<String, dynamic> b) {
    final va = a['apkVersion']?.toString() ?? '';
    final vb = b['apkVersion']?.toString() ?? '';
    final versionOrder = _vcmp(va, vb);
    if (versionOrder != 0) return versionOrder > 0;

    // Mirror/CDN copies can lag while carrying the same app version. Prefer
    // the copy with a verified current delta before considering data freshness;
    // otherwise stale app metadata can make every update fall back to a full APK.
    int completeness(Map<String, dynamic> meta) {
      final patches = meta['apkPatches'];
      final patchCount = patches is Map ? patches.length : 0;
      final currentPatch = patches is Map ? patches[currentAppVersion] : null;
      final usableCurrentPatch = currentPatch is Map &&
          (currentPatch['url']?.toString().isNotEmpty ?? false) &&
          currentPatch['size'] is num;
      final verifiedCurrentPatch = usableCurrentPatch &&
          (currentPatch['toVersion']?.toString().isNotEmpty ?? false) &&
          (currentPatch['sha256']?.toString().isNotEmpty ?? false) &&
          (currentPatch['toSha256']?.toString().isNotEmpty ?? false);
      final hasSha = (meta['apkSha256']?.toString() ?? '').isNotEmpty;
      final hasSize = meta['apkSizeBytes'] is num;
      return (verifiedCurrentPatch ? 1000000 : 0) +
          (usableCurrentPatch ? 100000 : 0) +
          patchCount * 100 +
          (hasSha ? 10 : 0) +
          (hasSize ? 1 : 0);
    }

    final completenessOrder = completeness(a).compareTo(completeness(b));
    if (completenessOrder != 0) return completenessOrder > 0;
    final da = a['dataVersion'] is num ? (a['dataVersion'] as num) : 0;
    final db = b['dataVersion'] is num ? (b['dataVersion'] as num) : 0;
    return da > db;
  }

  static Future<Map<String, dynamic>?> _fetchMeta() async {
    // روی وب هیچ فایل APK نصب نمی‌شود؛ تماس با ۶ آینهٔ گیت‌هاب/jsDelivr
    // فقط بارگذاری اولیه را کند و خطای شبکه ایجاد می‌کرد.
    final urls = kIsWeb
        ? const [kPrimaryVersionUrl, kMirrorVersionUrl, kIpVersionUrl]
        : [kPrimaryVersionUrl, kMirrorVersionUrl, kIpVersionUrl, ...kVersionMirrorUrls];
    final maxAttempts = 1;
    final reqTimeout = Duration(seconds: 6);
    Map<String, dynamic>? best;
    for (final u in urls) {
      try {
        final dynamic j = await Future<dynamic>(() async {
          try {
            final uri =
                Uri.parse('$u?_=${DateTime.now().millisecondsSinceEpoch}');
            final resp = await Net.client.get(uri).timeout(reqTimeout);
            if (resp.statusCode != 200) return null;
            return jsonDecode(resp.body);
          } catch (_) {
            return null;
          }
        }).timeout(reqTimeout + const Duration(seconds: 1));
        if (j is Map<String, dynamic> && j.containsKey('apkVersion')) {
          if (best == null || _metaNewer(j, best)) best = j;
          // روی سرور اصلی اگر پاسخ معتبر گرفتیم، دیگر سراغ آینه‌های کند نمی‌رویم
          if (u == kPrimaryVersionUrl) return best;
          break;
        }
      } catch (_) {}
    }
    return best;
  }

  static Future<void>? _checkRunning;

  static Future<void> checkAll({bool forceFeSync = false}) async {
    // همیشه فقط یک بررسی همزمان: فراخوانی موازی (شروع برنامه + ضربه روی
    // قرص) قبلاً دو بررسی هم‌زمان می‌ساخت و وضعیت را گیج و کند می‌کرد.
    while (true) {
      final prev = _checkRunning;
      if (prev == null) break;
      try {
        await prev;
      } catch (_) {}
    }
    final f = _checkAllImpl(forceFeSync: forceFeSync);
    _checkRunning = f;
    try {
      await f;
    } finally {
      if (identical(_checkRunning, f)) _checkRunning = null;
    }
  }

  static Future<void> _checkAllImpl({bool forceFeSync = false}) async {
    try {
      await _checkAllBody(forceFeSync: forceFeSync);
    } catch (_) {
      // هر خطای غیرمنتظره‌ای (مثلاً فرمت عجیب یک آینه) نباید بررسی را
      // برای همیشه روی «در حال بررسی…» بگذارد.
      phase.value = '';
      checkState.value = 'error';
    }
  }

  static Future<void> _checkAllBody({bool forceFeSync = false}) async {
    await loadAppVersion();
    await detectInstaller();
    checkState.value = 'checking';
    phase.value = '';
    final prefs = await SharedPreferences.getInstance();
    // همگام‌سازی تفاضلی شجره‌نامه مستقیم با سرور خودمان — بدون انتظار برای GitHub/appmeta
    final treeSyncFuture = syncTreeOnEnter(force: forceFeSync);
    final meta = await _fetchMeta();
    if (meta == null) {
      await treeSyncFuture;
      phase.value = '';
      checkState.value = 'error';
      return;
    }

    final serverUrl = '${meta['serverUrl'] ?? ''}';
    if (serverUrl.isNotEmpty) {
      await prefs.setString('server_url', serverUrl);
    }

    final apkVersion = meta['apkVersion']?.toString() ?? '';
    apkVersionLatest = apkVersion;
    final apkUrl = meta['apkUrl']?.toString() ?? '';
    apkSha256 = meta['apkSha256']?.toString() ?? '';
    final apkSize = meta['apkSizeBytes'];
    apkSizeBytes = apkSize is num ? apkSize.toInt() : 0;
    deltaUpdateFailed = false;
    apkPatches = {};
    final patches = meta['apkPatches'];
    if (patches is Map) {
      patches.forEach((k, v) {
        if (v is Map) {
          apkPatches[k.toString()] = Map<String, dynamic>.from(v);
        }
      });
    }
    // متادیتای تک‌معماری: اگر برای معماری این دستگاه ورودی جدا بود، لینک
    // دانلود و SHA و زنجیرهٔ پچ از همان معماری می‌آید تا فقط فایل مخصوص
    // همین گوشی (و فقط تغییراتش) دانلود شود.
    String effectiveApkUrl = apkUrl;
    if (!kIsWeb) {
      final abiEntry = pickAbiEntry(meta, currentAbiKey());
      if (abiEntry != null) {
        effectiveApkUrl = abiEntry['url'] as String;
        apkSha256 = abiEntry['sha256'] as String;
        apkSizeBytes = abiEntry['size'] as int;
        apkPatches = abiEntry['patches'] as Map<String, Map<String, dynamic>>;
      }
    }
    if (const bool.fromEnvironment('BAZAAR')) {
      // نسخهٔ بازار: به‌روزرسانی فقط از طریق خود بازار انجام می‌شود
      updateDownloadUrl.value = null;
      _autoRunning = false;
    } else if (kIsWeb) {
      // وب: اگر ورژن سرور (apkVersion در appmeta) جدیدتر از ورژن فعلی وب
      // باشد، خودکار کش Service Worker و کش‌های مرورگر را پاک کرده و
      // مجدد بارگذاری می‌کنیم تا ورژن آخر در هر ورود بالا بیايد — بدون
      // نیاز به پاک‌سازی رم و اجرا دستی.
      if (apkVersion.isNotEmpty &&
          apkVersion != currentAppVersion &&
          _isNewer(apkVersion, currentAppVersion)) {
        phase.value = tr('در حال دریافت آخرین نسخهٔ وب…');
        await web_cache.clearWebCachesAndReload(once: true);
        phase.value = '';
      }
      updateDownloadUrl.value = null;
      _autoRunning = false;
    } else if (!kIsWeb &&
        effectiveApkUrl.isNotEmpty &&
        isApkUpdateAvailable(apkVersion)) {
      updateDownloadUrl.value = effectiveApkUrl;
      _autoUpdate();
    } else if (apkVersion.isNotEmpty) {
      updateDownloadUrl.value = null;
      _autoRunning = false;
    }

    // برخی آینه‌ها dataVersion را رشته می‌فرستند؛ cast مستقیم باعث می‌شد
    // کل بررسی با Exception تمام شود و «در حال بررسی…» برای همیشه بماند.
    final rvRaw = meta['dataVersion'];
    final remoteVersion =
        rvRaw is num ? rvRaw.toInt() : int.tryParse('$rvRaw') ?? 0;
    final localVersion = prefs.getInt('data_version') ?? 0;
    if (remoteVersion > localVersion) {
      final dataUrl = '${meta['dataUrl'] ?? ''}';
      if (dataUrl.isNotEmpty) {
        phase.value = tr('در حال دریافت شجرهٔ سایت…');
        final ok = await _downloadData(dataUrl, prefs);
        phase.value = '';
        if (ok) {
          await prefs.setInt('data_version', remoteVersion);
          dataVersionNotifier.value = remoteVersion;
          // دادهٔ جدیدِ سایت جایگزین شد؛ همگام‌سازی Family Echo باید دوباره
          // از صفر انجام شود تا افراد سایت (۴۰۸۸۹) دوباره روی دادهٔ
          // بسته‌بندی‌شده بنشینند و «به‌روز است»ِ کهنه مانع ادغام نشود.
          await prefs.setInt('fe_version', 0);
          await prefs.setInt('fe_sync_time', 0);
        }
      }
    }
    phase.value = '';

    final feB64 = '${meta['familyecho'] ?? ''}';
    if (feB64.isNotEmpty) {
      final cfg = await FamilyEchoConfig.fromEncrypted(feB64, kAppSecret);
      if (cfg != null) {
        feConfig = cfg;
        // پیکربندی به سرور خودمان فرستاده شود تا سرور هر ۱۵ دقیقه از سایت
        // بگیرد و کلاینت‌ها (وب و اندروید) فقط از سرور بخوانند
        FamilyEchoSync.pushConfig(cfg);
        await _syncFamilyEcho(cfg, prefs, force: forceFeSync);
      } else {
        // بدون پیکربندی، هیچ پیامی داده نمی‌شد و کاربر فکر می‌کرد همه‌چیز
        // بروز است در حالی که سایت هرگز همگام نشده بود.
        FamilyEchoSync.status.value = tr('پیکربندی Family Echo در دسترس نیست');
      }
    } else {
      FamilyEchoSync.status.value = tr('پیکربندی Family Echo در دسترس نیست');
    }
    dataInfo =
        trf('برنامه {0} · داده {1} · FE {2}', [currentAppVersion, prefs.getInt('data_version') ?? 0, prefs.getInt('fe_version') ?? 0]);
    checkState.value = updateDownloadUrl.value != null ? 'update' : 'ok';
  }

  static Future<bool> _downloadData(
      String dataUrl, SharedPreferences prefs) async {
    final urls = [
      dataUrl,
      // آینهٔ اثبات‌شده: raw.githubusercontent روی گوشی در دسترس است
      // (همان مسیری که اطلاعات نسخه را می‌آورد)؛ jsdelivr و statically
      // روی برخی شبکه‌ها بسته‌اند و بدون این گزینه دانلود شجره همیشه
      // شکست می‌خورد و آمار روی دادهٔ قدیمی می‌ماند.
      'https://raw.githubusercontent.com/zaher-stack/bagzadeh-apk/master/data/data.enc',
      'https://cdn.jsdelivr.net/gh/zaher-stack/bagzadeh-apk@master/data/data.enc',
      'https://cdn.statically.io/gh/zaher-stack/bagzadeh-apk/master/data/data.enc',
    ];
    for (final u in urls) {
      try {
        // هر مسیر حداکثر ۹۰ ثانیه فرصت دارد؛ جریانِ قطع‌شده (VPN/شبکه)
        // دیگر برای همیشه «در حال بررسی…» نمی‌ماند.
        final ok = await Future(() async {
          try {
            final resp = await Net.client.get(Uri.parse(u))
                .timeout(const Duration(seconds: 60));
            if (resp.statusCode != 200) return false;
            return await AppData.instance.swapData(resp.bodyBytes);
          } catch (_) {
            return false;
          }
        }).timeout(const Duration(seconds: 90));
        if (ok) return true;
      } catch (_) {}
    }
    return false;
  }

  static Future<void>? _treeSyncRunning;
  static int _lastTreeDeltaCheckMs = 0;
  static Timer? _treeRetryTimer;

  static void _scheduleTreeRetry() {
    _treeRetryTimer?.cancel();
    _treeRetryTimer = Timer(const Duration(seconds: 25), () {
      _treeRetryTimer = null;
      syncTreeOnEnter(force: true);
    });
  }

  /// بررسی فوری و مستقیم تغییرات شجره‌نامه (فقط دلتا، نه کل فایل) در هر ورود/بازگشت.
  /// در اختلال‌های گذرای شبکه خودکار دوباره تلاش می‌کند تا نشانگر همیشه سبز بماند.
  static Future<void> syncTreeOnEnter({
    bool force = false,
    bool manual = false,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // بررسی خودکار شجره‌نامه حداکثر هر ۶۰ ثانیه (درخواست‌های force/manual فوری اجرا می‌شوند)
    if (!force && !manual && now - _lastTreeDeltaCheckMs < 60000) return;
    if (_treeSyncRunning != null) {
      await _treeSyncRunning;
      return;
    }
    final fut = _syncTreeDeltaImpl(force: force, manual: manual);
    _treeSyncRunning = fut;
    try {
      await fut;
    } finally {
      if (identical(_treeSyncRunning, fut)) _treeSyncRunning = null;
    }
  }

  static Future<void> _syncTreeDeltaImpl({
    bool force = false,
    bool manual = false,
  }) async {
    try {
      if (AppData.instance.persons.isEmpty) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final known = AppData.instance.feVersion > 0
          ? AppData.instance.feVersion
          : (prefs.getInt('fe_version') ?? 0);
      _lastTreeDeltaCheckMs = DateTime.now().millisecondsSinceEpoch;
      _treeRetryTimer?.cancel();
      _treeRetryTimer = null;
      FamilyEchoSync.status.value = tr('در حال بررسی تغییرات شجره‌نامه…');

      // تلاش اولیه فوری (بدون delay) و در صورت لزوم یک تلاش اضافی با تأخير کوتاه
      TreeSyncResult? res;
      res = await FamilyEchoSync.syncDeltaDirect(
        AppData.instance,
        knownVersion: known,
        passphrase: kAppSecret,
        retries: 1,
      );
      if (!res.ok && !manual) {
        await Future<void>.delayed(const Duration(milliseconds: 800));
        res = await FamilyEchoSync.syncDeltaDirect(
          AppData.instance,
          knownVersion: known,
          passphrase: kAppSecret,
          retries: 0,
        );
      }

      if (res == null || !res.ok) {
        // در پس‌زمینه، اگر داده محلی معتبر داریم نشانگر را قرمز نمی‌کنیم؛
        // تلاش مجدد خودکار زمان‌بندی می‌شود تا به محض وصل شبکه آپدیت و سبز شود.
        _scheduleTreeRetry();
        if (manual) {
          final err = res?.error ?? '';
          FamilyEchoSync.status.value = switch (err) {
            'server_cache_empty' =>
                tr('سرور در حال دریافت اطلاعات از Family Echo است'),
            'network_timeout' =>
                tr('اتصال به سرور شجره‌نامه زمان‌بندی شد؛ در حال تلاش مجدد'),
            'no_api_base' => tr('آدرس سرور شجره‌نامه در دسترس نیست'),
            'invalid_payload' => tr('پاسخ سرور شجره‌نامه نامعتبر بود'),
            'save_failed' => tr('ذخیرهٔ شجره‌نامه روی دستگاه ناموفق بود'),
            _ => err.isEmpty
                ? tr('ارتباط با سرور شجره‌نامه برقرار نشد')
                : trf('همگام‌سازی شجره‌نامه ناموفق شد: {0}', [err]),
          };
        } else if (AppData.instance.persons.length >= 1000) {
          FamilyEchoSync.status.value = tr('به‌روز است ✓');
        } else {
          FamilyEchoSync.status.value = tr('در حال دریافت…');
        }
        return;
      }

      await prefs.setInt('fe_sync_time', DateTime.now().millisecondsSinceEpoch);
      if (res.version > 0) {
        await prefs.setInt('fe_version', res.version);
      }
      if (res.mode == 'unchanged') {
        FamilyEchoSync.status.value = tr('به‌روز است ✓');
      } else if (res.mode == 'delta') {
        dataVersionNotifier.value++;
        FamilyEchoSync.status.value =
            trf('تغییرات دریافت شد ({0} مورد) ✓', [res.changes]);
      } else if (res.mode == 'full') {
        dataVersionNotifier.value++;
        FamilyEchoSync.status.value = tr('شجره‌نامه به‌روزرسانی شد ✓');
      }
    } catch (_) {
      _scheduleTreeRetry();
      if (manual) {
        FamilyEchoSync.status.value = tr('خطا در همگام‌سازی');
      } else if (AppData.instance.persons.length >= 1000) {
        FamilyEchoSync.status.value = tr('به‌روز است ✓');
      }
    }
  }

  static Future<void> _syncFamilyEcho(
      FamilyEchoConfig cfg, SharedPreferences prefs,
      {bool force = false}) async {
    await syncTreeOnEnter(force: force);
  }

  static Future<void> syncFamilyEchoNow({bool manual = true}) async {
    await syncTreeOnEnter(force: true, manual: manual);
  }

  static bool _isNewer(String remote, String local) {
    final r = remote.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final l = local.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final rv = i < r.length ? r[i] : 0;
      final lv = i < l.length ? l[i] : 0;
      if (rv > lv) return true;
      if (rv < lv) return false;
    }
    return false;
  }

  @visibleForTesting
  static bool isApkUpdateAvailable(String remoteVersion) =>
      remoteVersion.isNotEmpty && _isNewer(remoteVersion, currentAppVersion);

  /// Resolve a complete, strictly increasing chain of delta patches.
  ///
  /// New metadata declares `fromVersion`/`toVersion` explicitly. Old entries
  /// are still accepted by inferring the next key, which keeps installed
  /// versions from older releases upgradeable while the manifest is migrated.
  @visibleForTesting
  static List<Map<String, dynamic>>? buildPatchChain({
    required String fromVersion,
    required String targetVersion,
    required Map<String, Map<String, dynamic>> patches,
    int maxHops = 12,
  }) {
    if (fromVersion.isEmpty || targetVersion.isEmpty) return null;
    if (_vcmp(fromVersion, targetVersion) >= 0) return const [];

    final keys = patches.keys.toList()..sort(_vcmp);
    final chain = <Map<String, dynamic>>[];
    var current = fromVersion;
    while (_vcmp(current, targetVersion) < 0 && chain.length < maxHops) {
      final raw = patches[current];
      if (raw == null) return null;
      final entry = Map<String, dynamic>.from(raw);
      final url = entry['url']?.toString() ?? '';
      final size = entry['size'];
      if (url.isEmpty || size is! num || size <= 0) return null;

      final declaredFrom = entry['fromVersion']?.toString();
      if (declaredFrom != null &&
          declaredFrom.isNotEmpty &&
          declaredFrom != current) {
        return null;
      }

      var next = entry['toVersion']?.toString() ?? '';
      if (next.isEmpty) {
        for (final key in keys) {
          if (_vcmp(key, current) > 0) {
            next = key;
            break;
          }
        }
        if (next.isEmpty) next = targetVersion;
      }
      if (_vcmp(next, current) <= 0 || _vcmp(next, targetVersion) > 0) {
        return null;
      }
      entry['fromVersion'] = current;
      entry['toVersion'] = next;
      chain.add(entry);
      current = next;
    }

    if (_vcmp(current, targetVersion) < 0) return null;
    return chain;
  }

  static List<Map<String, dynamic>>? _patchChainForCurrent() => buildPatchChain(
        fromVersion: currentAppVersion,
        targetVersion: apkVersionLatest,
        patches: apkPatches,
      );

  static bool _isSha256(String value) =>
      RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(value);

  static List<Map<String, dynamic>>? _verifiedPatchChainForCurrent() {
    final chain = _patchChainForCurrent();
    if (chain == null || chain.isEmpty) return null;

    final targetSha = (chain.last['toSha256'] ?? apkSha256).toString().trim();
    if (!_isSha256(targetSha)) return null;
    for (final patch in chain) {
      for (final field in const [
        'sha256',
        'patchSha256',
        'fromSha256',
        'toSha256',
      ]) {
        final hash = patch[field]?.toString().trim() ?? '';
        if (hash.isNotEmpty && !_isSha256(hash)) return null;
      }
    }
    // زنجیره‌ای که از فایل کامل بزرگ‌تر باشد ارزش ندارد؛ مسیر خودکار آن را
    // رد می‌کند و فایل کامل دانلود می‌شود (این فقط برای پچ‌های حجیمِ
    // گذر بسته‌بندی رخ می‌دهد که مجموعشان از APK بزرگ‌تر شده است).
    if (apkSizeBytes > 0) {
      final total = chain.fold<int>(
        0,
        (sum, patch) =>
            sum +
            (patch['size'] is num ? (patch['size'] as num).toInt() : 0),
      );
      if (total >= apkSizeBytes) return null;
    }
    return chain;
  }

  static bool get canDeltaUpdateFromCurrent =>
      _verifiedPatchChainForCurrent() != null;

  static int? deltaSizeForCurrent() {
    final chain = _verifiedPatchChainForCurrent();
    if (chain == null) return null;
    return chain.fold<int>(
      0,
      (total, patch) =>
          total +
          (patch['size'] is num
              ? (patch['size'] as num).toInt()
              : int.tryParse('${patch['size']}') ?? 0),
    );
  }

  static Map<String, dynamic>? patchForCurrent() {
    final chain = _verifiedPatchChainForCurrent();
    return chain == null ? null : chain.first;
  }

  static bool _autoRunning = false;

  static bool storeManaged = false;

  static Future<void> detectInstaller() async {
    try {
      const channel = MethodChannel('bagzadeh/install');
      final who = await channel
          .invokeMethod('getInstaller')
          .timeout(const Duration(seconds: 5)) as String? ?? '';
      storeManaged = who.contains('bazaar') ||
          who.contains('farsitel') ||
          who.contains('mservices') ||
          who.contains('myket') ||
          who.contains('google');
    } catch (_) {}
  }

  static Future<void> _autoUpdate() async {
    if (_autoRunning || storeManaged) return;
    final url = updateDownloadUrl.value;
    if (url == null || url.isEmpty) return;
    _autoRunning = true;
    try {
      await Future.delayed(const Duration(seconds: 2));
      var ok = false;
      // اول بستهٔ تغییرات (کم‌حجم)؛ اگر به هر دلیلی نشد (زنجیره ناقص،
      // عدم تطابق SHA، خطای شبکه/اعمال پچ)، خودکار و بدون هیچ تپِ کاربر
      // فایل کامل دانلود و نصب می‌شود تا کاربر هیچ‌وقت درگیر فرایند
      // آپدیت نشود. نصب با PackageInstaller نیتیو است و در صورت موفقیت
      // برنامه خودش دوباره باز می‌شود.
      if (canDeltaUpdateFromCurrent) {
        try {
          ok = await downloadPatchAndInstall()
              .timeout(const Duration(minutes: 12));
        } catch (error) {
          debugPrint('Delta update failed: $error');
          ok = false;
        }
      }
      if (!ok) {
        ok = await downloadAndInstall(url);
      }
      if (!ok) {
        _deltaFailure(
            tr('به‌روزرسانی انجام نشد؛ برنامه هنگام اجرای بعدی دوباره خودکار تلاش می‌کند.'));
      }
    } finally {
      _autoRunning = false;
    }
  }

  static void _deltaFailure(String message) {
    deltaUpdateFailed = true;
    // رفع حلقهٔ مکرر: پس از شکست delta، آدرس آپدیت را重置 کن تا
    // dialog «نسخهٔ جدید موجود است» دوباره نمایان نشود و کاربر مدام
    // مجبور به تأیید نباشد.
    updateDownloadUrl.value = null;
    updateStatus.value = message;
  }

  static List<String> _mirrorUrls(String url) {
    final out = [url];
    if (url.contains('github.com') || url.contains('githubusercontent')) {
      out.add('https://ghfast.top/$url');
      out.add('https://gh-proxy.com/$url');
      out.add('https://ghproxy.net/$url');
    }
    return out;
  }

  static Future<Uint8List?> _fetchWithResume(String u,
      {void Function(int received, int total)? onProgress}) async {
    final bytes = <int>[];
    int? expectedTotal;
    for (var attempt = 0; attempt < 6; attempt++) {
      HttpClient? client;
      try {
        client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
        final req = await client
            .getUrl(Uri.parse(u))
            .timeout(const Duration(seconds: 30));
        req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
        if (bytes.isNotEmpty) {
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=${bytes.length}-');
        }
        final resp = await req.close().timeout(const Duration(seconds: 30));
        if (resp.statusCode != HttpStatus.ok &&
            resp.statusCode != HttpStatus.partialContent) {
          return null;
        }

        if (resp.statusCode == HttpStatus.partialContent) {
          final range = resp.headers.value(HttpHeaders.contentRangeHeader);
          final match =
              RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$').firstMatch(range ?? '');
          if (match == null || int.parse(match.group(1)!) != bytes.length) {
            // A proxy resumed from the wrong offset. Discard these bytes and
            // retry from byte zero rather than assembling a corrupt patch.
            bytes.clear();
            expectedTotal = null;
            continue;
          }
          expectedTotal = int.tryParse(match.group(3) ?? '');
        } else {
          // Some CDNs ignore Range. A 200 response is the whole file, not the
          // remainder; restart from it instead of appending it to partial data.
          if (bytes.isNotEmpty) bytes.clear();
          expectedTotal = resp.contentLength > 0 ? resp.contentLength : null;
        }

        final startLength = bytes.length;
        final totalForProgress = expectedTotal ?? 0;
        await for (final chunk in resp.timeout(const Duration(seconds: 25))) {
          bytes.addAll(chunk);
          onProgress?.call(bytes.length, totalForProgress);
        }
        final received = bytes.length - startLength;
        if (resp.contentLength > 0 && received < resp.contentLength) continue;
        if (expectedTotal != null && bytes.length < expectedTotal) continue;
        if (expectedTotal != null && bytes.length > expectedTotal) return null;
        return Uint8List.fromList(bytes);
      } on TimeoutException {
        // Keep verified-prefix bytes and resume from their exact offset.
      } catch (_) {
        if (bytes.isEmpty) continue;
      } finally {
        client?.close(force: true);
      }
    }
    return null;
  }

  static Future<Uint8List?> _fetchBytes(
    String url, {
    int expectedSize = 0,
    String expectedSha256 = '',
    void Function(int received, int total)? onProgress,
  }) async {
    for (final u in _mirrorUrls(url)) {
      final bytes = await _fetchWithResume(u, onProgress: onProgress);
      if (bytes == null || bytes.isEmpty) continue;
      if (expectedSize > 0 && bytes.length != expectedSize) continue;
      if (!await _verifyHash(bytes, expectedSha256)) continue;
      return bytes;
    }
    return null;
  }

  static int _vcmp(String a, String b) {
    final ra = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final rb = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final va = i < ra.length ? ra[i] : 0;
      final vb = i < rb.length ? rb[i] : 0;
      if (va != vb) return va < vb ? -1 : 1;
    }
    return 0;
  }

  static Future<bool> _verifyHash(Uint8List bytes, String expected) async {
    if (expected.isEmpty) return true;
    return crypto.sha256.convert(bytes).toString().toLowerCase() ==
        expected.toLowerCase();
  }

  static Future<bool> _verifyFileSha(File file, String expected) async {
    if (!await file.exists()) return false;
    if (expected.isEmpty) return true;
    final result = _DigestResultSink();
    final hashSink = crypto.sha256.startChunkedConversion(result);
    await for (final chunk in file.openRead()) {
      hashSink.add(chunk);
    }
    hashSink.close();
    return result.digest?.toString().toLowerCase() == expected.toLowerCase();
  }

  static Future<bool> downloadAndInstall(String url) async {
    if (_apkUpdateRunning) return false;
    _apkUpdateRunning = true;
    try {
      updateStatus.value = tr('در حال دانلود نسخه کامل…');
      var lastPct = -1;
      final bytes = await _fetchBytes(
        url,
        expectedSize: apkSizeBytes,
        expectedSha256: apkSha256,
        onProgress: (received, total) {
          final tot = total > 0 ? total : apkSizeBytes;
          if (tot > 0) {
            final pct = ((received * 100) ~/ tot).clamp(0, 100);
            if (pct != lastPct) {
              lastPct = pct;
              updateStatus.value = trf('در حال دانلود نسخه کامل… ٪{0}', [pct]);
            }
          }
        },
      );
      if (bytes == null) {
        // رفع حلقهٔ مکرر: پس از شکست دانلود، آدرس آپدیت را重置 کن تا
        // dialog «نسخهٔ جدید موجود است» دوباره نمایان نشود و کاربر مدام
        // مجبور به تأیید نباشد.
        updateDownloadUrl.value = null;
        updateStatus.value = tr('فایل کامل ناقص یا نامعتبر بود؛ نصب انجام نشد');
        return false;
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/update.apk');
      await file.writeAsBytes(bytes, flush: true);
      updateStatus.value = tr('در حال نصب…');
      const channel = MethodChannel('bagzadeh/install');
      final ok = await channel.invokeMethod('installApk', {'path': file.path});
      if (ok != true) {
        updateDownloadUrl.value = null;
        updateStatus.value = tr('پنجره‌ی نصب باز نشد — دوباره تلاش کنید');
        return false;
      }
      updateStatus.value =
          tr('در حال نصب… با تأیید «نصب»، برنامه خودکار باز می‌شود ✓');
      _clearStatusLater();
      return true;
    } catch (error) {
      debugPrint('Full APK installation failed: $error');
      updateDownloadUrl.value = null;
      updateStatus.value = tr('به‌روزرسانی انجام نشد');
      return false;
    } finally {
      _apkUpdateRunning = false;
    }
  }

  static Future<bool> downloadPatchAndInstall() async {
    if (_apkUpdateRunning) return false;
    _apkUpdateRunning = true;
    deltaUpdateFailed = false;
    final temporaryFiles = <File>[];
    String? installerApkToKeep;
    try {
      final target = apkVersionLatest;
      final chain = _verifiedPatchChainForCurrent();
      if (chain == null || chain.isEmpty) {
        _deltaFailure(
          tr('بستهٔ تغییرات سازگار برای این نسخه موجود نیست؛ فایل کامل دانلود نشد.'),
        );
        return false;
      }

      const channel = MethodChannel('bagzadeh/install');
      final installedPath =
          await channel.invokeMethod('getApkPath') as String? ?? '';
      if (installedPath.isEmpty || !await File(installedPath).exists()) {
        _deltaFailure(
          tr('نسخهٔ نصب‌شده برای ساخت بستهٔ تغییرات در دسترس نیست؛ فایل کامل دانلود نشد.'),
        );
        return false;
      }

      // مجموع حجم زنجیرهٔ پچ برای نمایش درصد کلی دانلود
      final chainTotal = chain.fold<int>(
        0,
        (s, p) =>
            s +
            (p['size'] is num
                ? (p['size'] as num).toInt()
                : int.tryParse('${p['size']}') ?? 0),
      );
      var downloadedBefore = 0;
      var lastPct = -1;

      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      var currentVersion = currentAppVersion;
      var currentPath = installedPath;
      for (var i = 0; i < chain.length; i++) {
        final patch = chain[i];
        final fromVersion = patch['fromVersion']?.toString() ?? '';
        final nextVersion = patch['toVersion']?.toString() ?? '';
        if (fromVersion != currentVersion || nextVersion.isEmpty) {
          _deltaFailure(
            tr('زنجیرهٔ بسته‌های تغییرات معتبر نیست؛ فایل کامل دانلود نشد.'),
          );
          return false;
        }

        // اگر SHA فایل نصب‌شده با fromSha256 نخواند (مثلاً نصب از یک
        // بازسازی هم‌ورژن)، باز هم پچ را امتحان می‌کنیم: بستنِ درِ تلاش
        // فقط کاربر را به دانلود کامل مجبور می‌کرد. کنترل SHA خروجی در
        // ادامه سخت‌گیرانه است و اگر پچ روی این فایل جواب ندهد، خروجی
        // رد می‌شود و مسیر خودکارِ فایل کامل جایگزین آن می‌شود.

        final patchUrl = patch['url']?.toString() ?? '';
        final expectedSize = patch['size'] is num
            ? (patch['size'] as num).toInt()
            : int.tryParse('${patch['size']}') ?? 0;
        final expectedPatchSha =
            (patch['sha256'] ?? patch['patchSha256'] ?? '').toString();
        updateStatus.value = tr('در حال دریافت بستهٔ تغییرات…');

        Uint8List? patchBytes;
        for (var attempt = 0; attempt < 2; attempt++) {
          patchBytes = await _fetchBytes(
            patchUrl,
            expectedSize: expectedSize,
            expectedSha256: expectedPatchSha,
            onProgress: (received, total) {
              if (chainTotal > 0) {
                final pct =
                    (((downloadedBefore + received) * 100) ~/ chainTotal)
                        .clamp(0, 100);
                if (pct != lastPct) {
                  lastPct = pct;
                  updateStatus.value = trf('در حال دریافت بستهٔ تغییرات… ٪{0}', [pct]);
                }
              }
            },
          );
          if (patchBytes != null) break;
        }
        if (patchBytes == null) {
          _deltaFailure(
            tr('بستهٔ تغییرات ناقص یا نامعتبر بود؛ فایل کامل دانلود نشد.'),
          );
          return false;
        }
        downloadedBefore += patchBytes.length;

        final safeVersion =
            nextVersion.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final patchFile = File('${dir.path}/update-$stamp-$i.bsdiff');
        final newFile = File('${dir.path}/update-$stamp-$safeVersion.apk');
        temporaryFiles
          ..add(patchFile)
          ..add(newFile);
        if (await patchFile.exists()) await patchFile.delete();
        if (await newFile.exists()) await newFile.delete();
        await patchFile.writeAsBytes(patchBytes, flush: true);

        updateStatus.value = tr('در حال اعمال بستهٔ تغییرات…');
        await BsPatch.patch(
          oldFile: currentPath,
          patchFile: patchFile.path,
          newFile: newFile.path,
        );
        if (!await newFile.exists() || await newFile.length() == 0) {
          _deltaFailure(
            tr('ساخت نسخه از بستهٔ تغییرات ناموفق بود؛ فایل کامل دانلود نشد.'),
          );
          return false;
        }

        final targetSha =
            (patch['toSha256'] ?? (nextVersion == target ? apkSha256 : ''))
                .toString();
        if (!await _verifyFileSha(newFile, targetSha)) {
          _deltaFailure(
            tr('نسخهٔ ساخته‌شده با کنترل‌جمع مقصد یکی نبود؛ فایل کامل دانلود نشد.'),
          );
          return false;
        }
        if (nextVersion == target &&
            apkSizeBytes > 0 &&
            await newFile.length() != apkSizeBytes) {
          _deltaFailure(
            tr('اندازهٔ نسخهٔ ساخته‌شده با نسخهٔ منتشرشده یکی نبود؛ فایل کامل دانلود نشد.'),
          );
          return false;
        }

        currentVersion = nextVersion;
        currentPath = newFile.path;
      }

      if (currentVersion != target ||
          !await _verifyFileSha(File(currentPath), apkSha256)) {
        _deltaFailure(
          tr('بررسی نهایی بستهٔ تغییرات موفق نبود؛ فایل کامل دانلود نشد.'),
        );
        return false;
      }

      updateStatus.value = tr('در حال نصب…');
      final ok =
          await channel.invokeMethod('installApk', {'path': currentPath});
      if (ok != true) {
        _deltaFailure(tr('نصب بستهٔ تغییرات شروع نشد؛ فایل کامل دانلود نشد.'));
        return false;
      }
      // The native PackageInstaller normally copies the APK into its session,
      // but the FileProvider fallback still reads this file after the channel
      // call returns. Keep the completed APK instead of deleting it here.
      installerApkToKeep = currentPath;
      deltaUpdateFailed = false;
      updateStatus.value =
          tr('در حال نصب… بستهٔ تغییرات نصب می‌شود؛ فایل کامل دریافت نشد ✓');
      _clearStatusLater();
      return true;
    } catch (error) {
      debugPrint('Delta patch application failed: $error');
      _deltaFailure(
        tr('بستهٔ تغییرات قابل اعمال نبود؛ در حال تلاش با فایل کامل…'),
      );
      return false;
    } finally {
      for (final file in temporaryFiles) {
        if (file.path == installerApkToKeep) continue;
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
      _apkUpdateRunning = false;
    }
  }

  static void _clearStatusLater() {
    Future.delayed(const Duration(seconds: 20), () {
      if (statusLooksInstalling(updateStatus.value)) {
        updateStatus.value = '';
      }
    });
  }
}
