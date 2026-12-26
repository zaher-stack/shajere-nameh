import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
import 'session.dart';
import 'theme.dart';

/// مدیریت یکپارچه و واکنش‌گرای عکس پروفایل در هر دو نسخه اندروید و وب.
class ProfilePhotos {
  /// با هر بار همگام‌سازی/آپلود/حذف افزایش می‌یابد تا تمام آواتارها فوری رفرش شوند.
  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  static final Map<String, String> _urls = {};
  static final Map<String, String> _local = {};
  static final Map<String, Uint8List> _memBytes = {};
  static final Map<String, Future<String?>> _futures = {};
  static bool loaded = false;

  static Uint8List? memBytesFor(String pid) => _memBytes[pid];
  static String? urlFor(String pid) => _urls[pid];

  /// آدرس دانلود باید متعلق به همین pid باشد (جلوگیری از جابه‌جایی عکس افراد)
  static bool _urlBelongsTo(String url, String pid) {
    if (url.isEmpty || pid.isEmpty) return false;
    final clean = url.split('?').first.split('#').first;
    final re = RegExp(
      'photo_${RegExp.escape(pid)}\\.(jpg|jpeg|png|webp)\$',
      caseSensitive: false,
    );
    return re.hasMatch(Uri.decodeComponent(clean));
  }

  static void _evictPath(String? pathOrUrl) {
    if (pathOrUrl == null || pathOrUrl.isEmpty) return;
    try {
      if (kIsWeb ||
          pathOrUrl.startsWith('http://') ||
          pathOrUrl.startsWith('https://')) {
        PaintingBinding.instance.imageCache
            .evict(NetworkImage(pathOrUrl));
      } else {
        PaintingBinding.instance.imageCache
            .evict(FileImage(File(pathOrUrl)));
      }
    } catch (_) {}
  }

  static Future<void> load() async {
    try {
      // ۵ سال تاریخچه و سقف ۵۰۰ تا عکس قدیمی پروفایل‌ها هیچ‌وقت ناپدید نشوند
      final list = await ChatService.syncLatest(
        'profiles',
        'profiles_cache',
        'id',
        defaultSinceHours: 24 * 365 * 5,
        limit: 500,
      );
      var changed = false;
      final seenPids = <String>{};
      for (final m in list) {
        final pid = '${m['pid'] ?? ''}';
        if (pid.isEmpty) continue;
        final isDel = '${m['del'] ?? 0}' == '1';
        final aurl = '${m['aurl'] ?? ''}';
        if (isDel || aurl.isEmpty) {
          if (_urls.remove(pid) != null) changed = true;
          _memBytes.remove(pid);
          _futures.remove(pid);
          if (!kIsWeb) {
            final oldLocal = _local.remove(pid);
            _evictPath(oldLocal);
            try {
              final lp = await ChatService.mediaPath('photo_$pid.jpg');
              if (File(lp).existsSync()) File(lp).deleteSync();
              final ow = File('$lp.owner');
              if (ow.existsSync()) ow.deleteSync();
            } catch (_) {}
          }
          continue;
        }
        if (!_urlBelongsTo(aurl, pid)) continue;
        seenPids.add(pid);
        if (_urls[pid] != aurl) {
          _evictPath(_urls[pid]);
          _urls[pid] = aurl;
          _futures.remove(pid);
          changed = true;
        }
      }
      // هر PID که قبلاً null کش شده بود یا آدرس جدید گرفته باید تازه بررسی شود
      _futures.clear();
      loaded = true;
      if (changed || seenPids.isNotEmpty) {
        version.value++;
      }
    } catch (_) {}
  }

  /// اعمال آنی عکس آپلودشده روی حافظه، دیسک محلی و آدرس سرور
  static Future<void> applyUploadedPhoto(
      String pid, Uint8List bytes, String? url) async {
    if (pid.isEmpty) return;
    _memBytes[pid] = bytes;
    if (url != null && url.isNotEmpty && _urlBelongsTo(url, pid)) {
      _evictPath(_urls[pid]);
      _urls[pid] = url;
      _evictPath(url);
    }
    if (!kIsWeb) {
      try {
        final name = 'photo_$pid.jpg';
        final dest = await ChatService.mediaPath(name);
        await File(dest).writeAsBytes(bytes, flush: true);
        await _tagOwner(pid, dest);
        _evictPath(dest);
        _local[pid] = dest;
      } catch (_) {}
    }
    _futures.remove(pid);
    version.value++;
  }

  /// حذف کامل عکس من از دستگاه و سرور (برای همه‌ی دستگاه‌ها)
  static Future<void> removeMyPhoto(String pid) async {
    if (pid.isEmpty) return;
    final oldUrl = _urls.remove(pid);
    _evictPath(oldUrl);
    _memBytes.remove(pid);
    _futures.remove(pid);
    if (!kIsWeb) {
      final oldLocal = _local.remove(pid);
      _evictPath(oldLocal);
      try {
        final lp = await ChatService.mediaPath('photo_$pid.jpg');
        if (File(lp).existsSync()) File(lp).deleteSync();
        final ow = File('$lp.owner');
        if (ow.existsSync()) ow.deleteSync();
      } catch (_) {}
    }
    version.value++;
    try {
      await ChatService.post('profiles', {
        'id': 'photo_$pid',
        'pid': pid,
        'aurl': '',
        'del': 1,
        't': DateTime.now().millisecondsSinceEpoch,
      }, noPush: true);
    } catch (_) {}
  }

  static Future<String?> pathFor(String pid, {bool fetch = true}) {
    if (pid.isEmpty) return Future.value(null);
    final cached = _futures[pid];
    if (cached != null) return cached;
    final fut = _pathFor(pid, fetch: fetch).then((val) {
      // نتیجهٔ null را هرگز برای همیشه کش نکن تا پس از اتمام load() نمایش داده شود!
      if (val == null) _futures.remove(pid);
      return val;
    });
    _futures[pid] = fut;
    return fut;
  }

  static Future<void> _tagOwner(String pid, String path) async {
    try {
      await File('$path.owner').writeAsString(pid);
    } catch (_) {}
  }

  static bool _ownerOk(String pid, String path) {
    final t = File('$path.owner');
    if (!t.existsSync()) return false;
    try {
      return t.readAsStringSync().trim() == pid;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> _pathFor(String pid, {bool fetch = true}) async {
    if (pid.isEmpty) return null;
    if (kIsWeb) {
      final url = _urls[pid];
      if (url == null || url.isEmpty || !_urlBelongsTo(url, pid)) return null;
      return url;
    }
    if (_local.containsKey(pid)) {
      final p = _local[pid]!;
      if (File(p).existsSync()) return p;
      _local.remove(pid);
    }
    final name = 'photo_$pid.jpg';
    final path = await ChatService.mediaPath(name);
    if (File(path).existsSync()) {
      if (_ownerOk(pid, path)) {
        _local[pid] = path;
        return path;
      }
      // بدون برچسب معتبر: اگر آدرس سرور داریم دوباره دانلود کن
      final url = _urls[pid];
      try {
        File(path).deleteSync();
      } catch (_) {}
      _local.remove(pid);
      if (url == null || url.isEmpty || !_urlBelongsTo(url, pid)) {
        return null;
      }
      final got = await ChatService.ensureMedia(name, url);
      if (got != null) {
        await _tagOwner(pid, got);
        _local[pid] = got;
        return got;
      }
      return null;
    }
    if (!fetch) return null;
    final url = _urls[pid];
    if (url == null || url.isEmpty || !_urlBelongsTo(url, pid)) return null;
    final got = await ChatService.ensureMedia(name, url);
    if (got != null) {
      await _tagOwner(pid, got);
      _local[pid] = got;
    }
    return got;
  }

  static Future<bool> setMyPhoto() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 720, imageQuality: 85);
    if (x == null) return false;
    final bytes = await x.readAsBytes();
    final pid = Session.myId;
    if (pid.isEmpty) return false;
    await applyUploadedPhoto(pid, bytes, null);
    final name = 'photo_$pid.jpg';
    final meta = {
      'id': 'photo_$pid',
      'pid': pid,
      't': DateTime.now().millisecondsSinceEpoch,
    };
    final url = await ChatService.postWithFileUrl('profiles', meta, bytes, name);
    if (url != null) {
      await applyUploadedPhoto(pid, bytes, url);
      return true;
    }
    return false;
  }
}

/// آواتار گرد با عکس یا حرف اول — واکنش‌گرا در اندروید و وب
class UserAvatar extends StatelessWidget {
  final String pid;
  final String name;
  final double radius;
  final VoidCallback? onTap;
  const UserAvatar({
    super.key,
    required this.pid,
    required this.name,
    this.radius = 14,
    this.onTap,
  });

  Widget _fallback(BuildContext context, String letter) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // رنگ کاملاً کدر (غیرشفاف) تا الگوی پس‌زمینهٔ doodle از پشت دایره دیده نشود
    final bg = Color.alphaBlend(
      Brand.teal.withValues(alpha: isDark ? 0.28 : 0.16),
      isDark ? const Color(0xFF17212B) : Colors.white,
    );
    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Text(
        letter,
        style: TextStyle(
          fontSize: radius * 0.8,
          color: isDark ? Colors.white : Brand.navy,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '؟' : name.trim().characters.first;
    final size = radius * 2;
    final px = (size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(32, 256);
    final child = ValueListenableBuilder<int>(
      valueListenable: ProfilePhotos.version,
      builder: (_, __, ___) {
        final mem = ProfilePhotos.memBytesFor(pid);
        if (mem != null) {
          return ClipOval(
            child: Image.memory(
              mem,
              width: size,
              height: size,
              cacheWidth: px,
              cacheHeight: px,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => _fallback(context, letter),
            ),
          );
        }
        return FutureBuilder<String?>(
          future: ProfilePhotos.pathFor(pid),
          builder: (ctx, snap) {
            final p = snap.data;
            if (p != null && p.isNotEmpty) {
              final isNet = kIsWeb ||
                  p.startsWith('http://') ||
                  p.startsWith('https://');
              return ClipOval(
                child: isNet
                    ? Image.network(
                        p,
                        width: size,
                        height: size,
                        cacheWidth: px,
                        cacheHeight: px,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, __, ___) => _fallback(context, letter),
                      )
                    : Image.file(
                        File(p),
                        width: size,
                        height: size,
                        cacheWidth: px,
                        cacheHeight: px,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, __, ___) => _fallback(context, letter),
                      ),
              );
            }
            return _fallback(context, letter);
          },
        );
      },
    );
    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, child: child);
  }
}
