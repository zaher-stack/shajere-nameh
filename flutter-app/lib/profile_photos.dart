import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
import 'session.dart';
import 'theme.dart';
import 'package:http/http.dart' as http;

/// عکس پروفایل کاربران — همگام‌سازی از طریق کانال profiles
///
/// قاعدهٔ مالکیت: هر فایل عکس فقط متعلق به همان pid است:
/// ۱) آدرس دانلود (aurl) باید نام فایل `photo_<pid>.jpg` داشته باشد؛
/// ۲) هر فایل محلی برچسب `.owner` با pid خودش دارد و هنگام خواندن
///    برچسب بررسی می‌شود (فایل بدون برچسب = قابل‌اعتماد نیست، پاک و
///    از نو دانلود می‌شود)؛
/// ۳) اگر پستی با pid دیگر، دقیقاً همان عکس من را داشته باشد (پست
///    اشتباهِ قدیمی)، با پیام جایگزین (tombstone) باطل می‌شود تا روی
///    همهٔ دستگاه‌ها از بین برود.
class ProfilePhotos {
  static final Map<String, String> _urls = {};
  static final Map<String, String> _local = {};
  static final Map<String, Future<String?>> _futures = {};
  static bool loaded = false;

  /// آدرس دانلود فقط اگر نام فایلش دقیقاً متعلق به همین pid باشد
  static bool _urlBelongsTo(String url, String pid) {
    final want = 'photo_$pid.jpg';
    return url.endsWith(want);
  }

  static Future<void> load() async {
    try {
      final list = await ChatService.syncLatest('profiles', 'profiles_cache', 'id');
      for (final m in list) {
        final pid = '${m['pid'] ?? ''}';
        final aurl = '${m['aurl'] ?? ''}';
        if (pid.isNotEmpty && aurl.isNotEmpty && _urlBelongsTo(aurl, pid)) {
          _urls[pid] = aurl;
        }
      }
      loaded = true;
    } catch (_) {}
    // درمان پست‌های اشتباهِ قدیمی (عکس من زیر pid دیگر) — در پس‌زمینه
    Future(() async {
      try {
        await _healWrongPosts();
      } catch (_) {}
    });
  }

  /// اگر پستی با pid دیگر دقیقاً همان بایت‌های عکس مرا داشته باشد،
  /// پیام جایگزین (بدون pid و بدون عکس) می‌فرستیم تا همه جا حذف شود.
  static Future<void> _healWrongPosts() async {
    final myId = Session.myId;
    if (myId.isEmpty || _urls.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final myPhoto = prefs.getString('my_photo') ?? '';
    if (myPhoto.isEmpty || !File(myPhoto).existsSync()) return;
    final checked =
        (prefs.getStringList('photo_xchecked') ?? <String>[]).toSet();
    final targets = _urls.entries
        .where((e) => e.key != myId && !checked.contains(e.key))
        .toList();
    if (targets.isEmpty) return;
    late final List<int> myHash;
    try {
      final bytes = await File(myPhoto).readAsBytes();
      myHash = sha256.convert(bytes).bytes;
    } catch (_) {
      return;
    }
    for (final e in targets) {
      try {
        final resp = await http
            .get(Uri.parse(e.value))
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode != 200) {
          continue; // بدون بررسی موفق، دوباره تلاش می‌شود
        }
        final h = sha256.convert(resp.bodyBytes).bytes;
        if (h.length == myHash.length && !_bytesDiffer(h, myHash)) {
          // پست اشتباه: باطل‌سازی با پیام جدیدتر با همان id
          await ChatService.post('profiles', {
            'id': 'photo_${e.key}',
            't': DateTime.now().millisecondsSinceEpoch,
          });
          _urls.remove(e.key);
          // فایل محلیِ آلوده (محتوای عکس من) هم پاک می‌شود
          _local.remove(e.key);
          _futures.remove(e.key);
          try {
            final lp = await ChatService.mediaPath('photo_${e.key}.jpg');
            if (File(lp).existsSync()) File(lp).deleteSync();
            final ow = File('$lp.owner');
            if (ow.existsSync()) ow.deleteSync();
          } catch (_) {}
        }
        checked.add(e.key); // بررسی شد — تکرار لازم نیست
      } catch (_) {}
    }
    try {
      await prefs.setStringList('photo_xchecked', checked.toList());
    } catch (_) {}
  }

  static bool _bytesDiffer(List<int> a, List<int> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return true;
    }
    return false;
  }

  static Future<String?> pathFor(String pid, {bool fetch = true}) {
    final cached = _futures[pid];
    if (cached != null) return cached;
    final fut = _pathFor(pid, fetch: fetch);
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
      // وب: فایل محلی نداریم — آدرس مستقیم سرور (کلید = pid، بدون قاطی‌شدن)
      final url = _urls[pid];
      if (url == null || url.isEmpty || !_urlBelongsTo(url, pid)) return null;
      return url;
    }
    if (_local.containsKey(pid)) {
      final p = _local[pid]!;
      return File(p).existsSync() ? p : null;
    }
    final name = 'photo_$pid.jpg';
    final path = await ChatService.mediaPath(name);
    if (File(path).existsSync()) {
      if (_ownerOk(pid, path)) {
        _local[pid] = path;
        return path;
      }
      // بدون برچسب: یا از پیش اشتباه نوشته شده یا مال نسخهٔ قدیمی است؛
      // اگر آدرس معتبر داریم از نو می‌گیریم، وگرنه حذف می‌شود.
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

  static Future<void> setMyPhoto() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 512, imageQuality: 80);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    final pid = Session.myId;
    if (pid.isEmpty) return;
    final name = 'photo_$pid.jpg';
    if (kIsWeb) {
      // وب: کش فایل سیستمی نداریم؛ عکس مستقیم از سرور نمایش داده می‌شود
      _futures.remove(pid);
    } else {
      final dest = await ChatService.mediaPath(name);
      await File(dest).writeAsBytes(bytes);
      await _tagOwner(pid, dest);
      _local[pid] = dest;
      _futures.remove(pid);
    }
    final meta = {
      'id': 'photo_$pid',
      'pid': pid,
      't': DateTime.now().millisecondsSinceEpoch,
    };
    await ChatService.postWithFile('profiles', meta, bytes, name);
  }
}

/// آواتار با عکس یا حرف اول
class UserAvatar extends StatelessWidget {
  final String pid;
  final String name;
  final double radius;
  final VoidCallback? onTap;
  const UserAvatar(
      {super.key,
      required this.pid,
      required this.name,
      this.radius = 14,
      this.onTap});

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '؟' : name.trim().characters.first;
    final child = FutureBuilder<String?>(
      future: ProfilePhotos.pathFor(pid),
      builder: (ctx, snap) {
        final String? p = snap.data;
        if (p != null) {
          final String path = p;
          return CircleAvatar(
            radius: radius,
            backgroundColor: Brand.teal.withOpacity(0.15),
            child: kIsWeb
                ? Image.network(path, fit: BoxFit.cover)
                : Image.file(File(path), fit: BoxFit.cover),
          );
        }
        return CircleAvatar(
          radius: radius,
          backgroundColor: Brand.teal.withOpacity(0.15),
          child: Text(letter,
              style: TextStyle(
                  fontSize: radius * 0.8,
                  color: Brand.navy,
                  fontWeight: FontWeight.bold)),
        );
      },
    );
    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, child: child);
  }
}
