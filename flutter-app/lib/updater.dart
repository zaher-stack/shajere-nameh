import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bspatch/flutter_bspatch.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'crypto.dart';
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
    'https://github.com/zaher-stack/bagzadeh-apk/releases/download/v1.0/version.json';
const String kAppVersion = '1.16.6';

class Updater {
  static final ValueNotifier<String?> updateDownloadUrl = ValueNotifier(null);
  static final ValueNotifier<int> dataVersionNotifier = ValueNotifier(0);
  static final ValueNotifier<String> checkState = ValueNotifier('idle');
  static FamilyEchoConfig? feConfig;
  static String apkSha256 = '';
  static String apkVersionLatest = '';
  static Map<String, Map<String, dynamic>> apkPatches = {};
  static String dataInfo = '—';
  static final ValueNotifier<String> updateStatus = ValueNotifier('');

  static bool _metaNewer(Map<String, dynamic> a, Map<String, dynamic> b) {
    final da = (a['dataVersion'] ?? 0) as num;
    final db = (b['dataVersion'] ?? 0) as num;
    if (da != db) return da > db;
    final va = (a['apkVersion'] ?? '') as String;
    final vb = (b['apkVersion'] ?? '') as String;
    return _isNewer(va, vb);
  }

  static Future<Map<String, dynamic>?> _fetchMeta() async {
    final urls = [kPrimaryVersionUrl, ...kVersionMirrorUrls];
    Map<String, dynamic>? best;
    for (final u in urls) {
      for (var attempt = 0; attempt < 2; attempt++) {
        HttpClient? client;
        try {
          client = HttpClient()
            ..connectionTimeout = const Duration(seconds: 12);
          final uri =
              Uri.parse('$u?_=${DateTime.now().millisecondsSinceEpoch}');
          final req = await client.getUrl(uri);
          final resp = await req.close().timeout(const Duration(seconds: 15));
          if (resp.statusCode == 200) {
            final body = await resp
                .transform(utf8.decoder)
                .join()
                .timeout(const Duration(seconds: 15));
            client.close();
            final j = jsonDecode(body);
            if (j is Map<String, dynamic> && j.containsKey('apkVersion')) {
              if (best == null || _metaNewer(j, best)) best = j;
              break;
            }
          } else {
            client.close();
          }
        } catch (_) {
          client?.close();
        }
      }
    }
    return best;
  }

  static Future<void> checkAll({bool forceFeSync = false}) async {
    await detectInstaller();
    checkState.value = 'checking';
    final meta = await _fetchMeta();
    if (meta == null) {
      checkState.value = 'error';
      return;
    }

    final prefs = await SharedPreferences.getInstance();

    final serverUrl = (meta['serverUrl'] ?? '') as String;
    if (serverUrl.isNotEmpty) {
      await prefs.setString('server_url', serverUrl);
    }

    final apkVersion = (meta['apkVersion'] ?? '') as String;
    apkVersionLatest = apkVersion;
    final apkUrl = (meta['apkUrl'] ?? '') as String;
    apkSha256 = (meta['apkSha256'] ?? '') as String;
    apkPatches = {};
    final patches = meta['apkPatches'];
    if (patches is Map) {
      patches.forEach((k, v) {
        if (v is Map) {
          apkPatches[k.toString()] = Map<String, dynamic>.from(v);
        }
      });
    }
    if (const bool.fromEnvironment('BAZAAR')) {
      // نسخهٔ بازار: به‌روزرسانی فقط از طریق خود بازار انجام می‌شود
      updateDownloadUrl.value = null;
      _autoRunning = false;
    } else if (apkVersion.isNotEmpty &&
        apkUrl.isNotEmpty &&
        _isNewer(apkVersion, kAppVersion)) {
      updateDownloadUrl.value = apkUrl;
      _autoUpdate();
    } else if (apkVersion.isNotEmpty) {
      updateDownloadUrl.value = null;
      _autoRunning = false;
    }

    final remoteVersion = (meta['dataVersion'] as num).toInt();
    final localVersion = prefs.getInt('data_version') ?? 0;
    if (remoteVersion > localVersion) {
      final dataUrl = (meta['dataUrl'] ?? '') as String;
      if (dataUrl.isNotEmpty) {
        final ok = await _downloadData(dataUrl, prefs);
        if (ok) {
          await prefs.setInt('data_version', remoteVersion);
          dataVersionNotifier.value = remoteVersion;
        }
      }
    }

    final feB64 = (meta['familyecho'] ?? '') as String;
    if (feB64.isNotEmpty) {
      final cfg = await FamilyEchoConfig.fromEncrypted(feB64, kAppSecret);
      if (cfg != null) {
        feConfig = cfg;
        await _syncFamilyEcho(cfg, prefs, force: forceFeSync);
      }
    }
    dataInfo =
        'برنامه $kAppVersion · داده ${prefs.getInt('data_version') ?? 0} · FE ${prefs.getInt('fe_version') ?? 0}';
    checkState.value = updateDownloadUrl.value != null ? 'update' : 'ok';
  }

  static Future<bool> _downloadData(
      String dataUrl, SharedPreferences prefs) async {
    final urls = [
      dataUrl,
      'https://cdn.jsdelivr.net/gh/zaher-stack/bagzadeh-apk@master/data/data.enc',
      'https://cdn.statically.io/gh/zaher-stack/bagzadeh-apk/master/data/data.enc',
    ];
    for (final u in urls) {
      try {
        final c2 = HttpClient()
          ..connectionTimeout = const Duration(seconds: 25);
        final req2 = await c2.getUrl(Uri.parse(u));
        final resp2 = await req2.close();
        if (resp2.statusCode != 200) {
          c2.close();
          continue;
        }
        final bytes = <int>[];
        await for (final chunk in resp2) {
          bytes.addAll(chunk);
        }
        c2.close();
        final ok = await AppData.instance.swapData(Uint8List.fromList(bytes));
        if (ok) return true;
      } catch (_) {}
    }
    return false;
  }

  static Future<void> _syncFamilyEcho(
      FamilyEchoConfig cfg, SharedPreferences prefs,
      {bool force = false}) async {
    try {
      final last = prefs.getInt('fe_sync_time') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!force && now - last < 6 * 3600 * 1000) return;
      final known = prefs.getInt('fe_version') ?? 0;
      FamilyEchoSync.status.value = 'در حال بررسی Family Echo…';
      final version = await FamilyEchoSync.fetchVersion(cfg);
      if (version == null) {
        FamilyEchoSync.status.value = 'اتصال به Family Echo برقرار نشد';
        return;
      }
      await prefs.setInt('fe_sync_time', now);
      if (version == known && !force) {
        FamilyEchoSync.status.value = 'به‌روز است';
        return;
      }
      FamilyEchoSync.status.value = 'در حال دریافت تغییرات…';
      final ok = await FamilyEchoSync.sync(AppData.instance, cfg,
          passphrase: kAppSecret);
      if (ok) {
        await prefs.setInt('fe_version', version);
        dataVersionNotifier.value++;
        FamilyEchoSync.status.value = 'به‌روزرسانی از Family Echo انجام شد ✓';
      } else {
        FamilyEchoSync.status.value = 'همگام‌سازی انجام نشد';
      }
    } catch (_) {
      FamilyEchoSync.status.value = 'خطا در همگام‌سازی';
    }
  }

  static Future<void> syncFamilyEchoNow() async {
    final prefs = await SharedPreferences.getInstance();
    final cfg = feConfig;
    if (cfg == null) {
      FamilyEchoSync.status.value = 'پیکربندی Family Echo در دسترس نیست';
      return;
    }
    await _syncFamilyEcho(cfg, prefs, force: true);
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

  static Map<String, dynamic>? patchForCurrent() => apkPatches[kAppVersion];

  static bool _autoRunning = false;

  static bool storeManaged = false;

  static Future<void> detectInstaller() async {
    try {
      const channel = MethodChannel('bagzadeh/install');
      final who = await channel.invokeMethod('getInstaller') as String? ?? '';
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
    if (url == null) return;
    _autoRunning = true;
    try {
      await Future.delayed(const Duration(seconds: 2));
      await downloadPatchAndInstall(url).timeout(const Duration(minutes: 8));
    } catch (_) {
      updateStatus.value = 'به‌روزرسانی بعداً دوباره تلاش می‌شود';
    } finally {
      _autoRunning = false;
    }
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

  static Future<Uint8List?> _fetchWithResume(String u) async {
    final bytes = <int>[];
    for (var attempt = 0; attempt < 6; attempt++) {
      try {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 30);
        final req = await client.getUrl(Uri.parse(u));
        if (bytes.isNotEmpty) {
          req.headers.set('Range', 'bytes=${bytes.length}-');
        }
        final resp = await req.close().timeout(const Duration(seconds: 30));
        final resumed = resp.statusCode == 206;
        if (!resumed && resp.statusCode != 200) {
          client.close();
          return null;
        }
        if (!resumed) bytes.clear();
        final expected = resp.contentLength;
        final startLen = bytes.length;
        await resp.timeout(const Duration(seconds: 25)).forEach(bytes.addAll);
        client.close();
        if (expected > 0 && bytes.length < startLen + expected) {
          continue;
        }
        return Uint8List.fromList(bytes);
      } on TimeoutException {
        // stalled -> keep partial, resume next attempt
      } catch (_) {
        if (bytes.isEmpty) continue;
      }
    }
    return null;
  }

  static Future<Uint8List?> _fetchBytes(String url) async {
    for (final u in _mirrorUrls(url)) {
      final bytes = await _fetchWithResume(u);
      if (bytes != null && bytes.isNotEmpty) return bytes;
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

  static Future<bool> _verifySha(Uint8List bytes) async {
    if (apkSha256.isEmpty) return true;
    final digest = await Sha256().hash(bytes);
    final hex =
        digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return hex == apkSha256;
  }

  static Future<bool> downloadAndInstall(String url) async {
    try {
      updateStatus.value = 'در حال دانلود نسخه کامل…';
      final bytes = await _fetchBytes(url);
      if (bytes == null) {
        updateStatus.value = 'دانلود ممکن نشد';
        return false;
      }
      if (!await _verifySha(bytes)) {
        updateStatus.value = 'فایل معتبر نبود';
        return false;
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/update.apk');
      await file.writeAsBytes(bytes);
      updateStatus.value = 'در حال نصب…';
      const channel = MethodChannel('bagzadeh/install');
      final ok = await channel.invokeMethod('installApk', {'path': file.path});
      if (ok != true) {
        updateStatus.value = 'پنجره‌ی نصب باز نشد — دوباره تلاش کنید';
        return false;
      }
      updateStatus.value =
          'در حال نصب… با تأیید «نصب»، برنامه خودکار باز می‌شود ✓';
      _clearStatusLater();
      return true;
    } catch (_) {
      updateStatus.value = 'به‌روزرسانی انجام نشد';
      return false;
    }
  }

  static Future<bool> downloadPatchAndInstall(String fullUrl) async {
    try {
      const channel = MethodChannel('bagzadeh/install');
      final dir = await getTemporaryDirectory();
      var curVer = kAppVersion;
      var curPath = await channel.invokeMethod('getApkPath') as String?;
      if (curPath == null || curPath.isEmpty) {
        return downloadAndInstall(fullUrl);
      }
      final target = apkVersionLatest;
      final keys = apkPatches.keys.toList()..sort(_vcmp);
      String? nextAfter(String v) {
        for (final k in keys) {
          if (_vcmp(k, v) > 0) return k;
        }
        return target.isNotEmpty ? target : null;
      }

      var hops = 0;
      while (target.isNotEmpty && _vcmp(curVer, target) < 0 && hops < 12) {
        final patch = apkPatches[curVer];
        if (patch == null) break;
        final nextVer = nextAfter(curVer) ?? target;
        updateStatus.value = 'در حال دانلود بسته‌ی به‌روزرسانی…';
        var patchBytes = await _fetchBytes(patch['url'] as String);
        final expSize = ((patch['size'] ?? 0) as num).toInt();
        if (patchBytes != null && expSize > 0 && patchBytes.length != expSize) {
          patchBytes = await _fetchBytes(patch['url'] as String);
        }
        if (patchBytes == null ||
            (expSize > 0 && patchBytes.length != expSize)) {
          break;
        }
        final patchFile = File('${dir.path}/update_$hops.bsdiff');
        await patchFile.writeAsBytes(patchBytes);
        updateStatus.value = 'در حال ساخت نسخه‌ی جدید…';
        final newFile = File('${dir.path}/update_$hops.apk');
        await BsPatch.patch(
          oldFile: curPath!,
          patchFile: patchFile.path,
          newFile: newFile.path,
        );
        await patchFile.delete().catchError((_) => File(''));
        curVer = nextVer;
        curPath = newFile.path;
        hops++;
      }

      if (hops > 0 && _vcmp(curVer, target) >= 0 && curPath != null) {
        final newBytes = await File(curPath).readAsBytes();
        if (!await _verifySha(newBytes)) {
          updateStatus.value = 'بسته معتبر نبود؛ دانلود کامل…';
          return downloadAndInstall(fullUrl);
        }
        updateStatus.value = 'در حال نصب…';
        final ok = await channel.invokeMethod('installApk', {'path': curPath});
        if (ok != true) {
          updateStatus.value = 'پنجره‌ی نصب باز نشد — دوباره تلاش کنید';
          return false;
        }
        updateStatus.value =
            'در حال نصب… با تأیید «نصب»، برنامه خودکار باز می‌شود ✓';
        _clearStatusLater();
        return true;
      }
      return downloadAndInstall(fullUrl);
    } catch (_) {
      return downloadAndInstall(fullUrl);
    }
  }

  static void _clearStatusLater() {
    Future.delayed(const Duration(seconds: 20), () {
      if (updateStatus.value.contains('نصب')) {
        updateStatus.value = '';
      }
    });
  }
}
