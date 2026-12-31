import 'dart:io';
import 'i18n.dart';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
import 'crop_screen.dart' deferred as crop_screen;
import 'profile_photos.dart';
import 'session.dart';

class ProfilePhoto {
  static Future<String?> path() async {
    final pid = Session.myId;
    if (!kIsWeb) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final p = prefs.getString('my_photo');
        if (p != null && p.isNotEmpty && File(p).existsSync()) return p;
      } catch (_) {}
    }
    if (pid.isNotEmpty) {
      return ProfilePhotos.pathFor(pid);
    }
    return null;
  }

  static Future<void> clear() async {
    if (!kIsWeb) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final p = prefs.getString('my_photo');
        if (p != null && p.isNotEmpty) {
          PaintingBinding.instance.imageCache.evict(FileImage(File(p)));
          try {
            File(p).deleteSync();
          } catch (_) {}
        }
        await prefs.remove('my_photo');
      } catch (_) {}
    }
    if (Session.myId.isNotEmpty) {
      await ProfilePhotos.removeMyPhoto(Session.myId);
    }
  }

  /// انتخاب از گالری → کراپ مربعی → نمایش آنی + آپلود روی سرور (اندروید و وب)
  static Future<String?> pickAndSave(BuildContext context) async {
    final x = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 90,
    );
    if (x == null) return null;
    final rawBytes = await x.readAsBytes();
    if (!context.mounted) return null;
    try {
      await crop_screen.loadLibrary();
    } catch (_) {
      return null;
    }
    if (!context.mounted) return null;
    final croppedBytes = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(builder: (_) => crop_screen.CropScreen(bytes: rawBytes)),
    );
    if (croppedBytes == null || croppedBytes.isEmpty) return null;

    final pid = Session.myId;
    String? localDest;
    if (!kIsWeb) {
      try {
        final dir = await getApplicationDocumentsDirectory();
        final dest = File('${dir.path}/my_photo.jpg');
        await dest.writeAsBytes(croppedBytes, flush: true);
        PaintingBinding.instance.imageCache.evict(FileImage(dest));
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('my_photo', dest.path);
        localDest = dest.path;
      } catch (_) {}
    }

    // نمایش فوری (۰ میلی‌ثانیه) در تمام آواتارهای خودم روی وب و اندروید
    if (pid.isNotEmpty) {
      await ProfilePhotos.applyUploadedPhoto(pid, croppedBytes, null);
    }

    // همگام‌سازی واقعی با سرور برای نمایش در همهٔ دستگاه‌ها و برای دیگران
    String? uploadedUrl;
    if (pid.isNotEmpty) {
      try {
        final name = 'photo_$pid.jpg';
        uploadedUrl = await ChatService.postWithFileUrl('profiles', {
          'id': 'photo_$pid',
          'pid': pid,
          't': DateTime.now().millisecondsSinceEpoch,
        }, croppedBytes, name);
        if (uploadedUrl != null) {
          await ProfilePhotos.applyUploadedPhoto(pid, croppedBytes, uploadedUrl);
        }
      } catch (_) {}
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            uploadedUrl != null
                ? tr('عکس پروفایل ذخیره و برای همه همگام‌سازی شد ✓')
                : tr('عکس روی این دستگاه ذخیره شد؛ اما همگام‌سازی با سرور انجام نشد.'),
          ),
        ),
      );
    }
    return uploadedUrl ?? localDest ?? (pid.isNotEmpty ? 'mem:$pid' : null);
  }
}

class MyAvatar extends StatelessWidget {
  final double radius;
  final String letter;
  final double letterSize;
  const MyAvatar({
    super.key,
    required this.radius,
    required this.letter,
    this.letterSize = 18,
  });

  Widget _fallback() => CircleAvatar(
        radius: radius,
        backgroundColor: Colors.white.withOpacity(0.2),
        child: Text(
          letter,
          style: TextStyle(
            color: Colors.white,
            fontSize: letterSize,
            fontWeight: FontWeight.bold,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;
    return ValueListenableBuilder<int>(
      valueListenable: ProfilePhotos.version,
      builder: (_, __, ___) {
        final mem = ProfilePhotos.memBytesFor(Session.myId);
        if (mem != null) {
          return ClipOval(
            child: Image.memory(
              mem,
              width: size,
              height: size,
              cacheWidth: (size * 3).round(),
              cacheHeight: (size * 3).round(),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallback(),
            ),
          );
        }
        return FutureBuilder<String?>(
          future: ProfilePhoto.path(),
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
                        cacheWidth: (size * 3).round(),
                        cacheHeight: (size * 3).round(),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _fallback(),
                      )
                    : Image.file(
                        File(p),
                        width: size,
                        height: size,
                        cacheWidth: (size * 3).round(),
                        cacheHeight: (size * 3).round(),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _fallback(),
                      ),
              );
            }
            return _fallback();
          },
        );
      },
    );
  }
}
