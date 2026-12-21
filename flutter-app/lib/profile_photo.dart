import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
import 'crop_screen.dart';
import 'profile_photos.dart';
import 'session.dart';

class ProfilePhoto {
  static Future<String?> path() async {
    final prefs = await SharedPreferences.getInstance();
    final p = prefs.getString('my_photo');
    if (p != null && File(p).existsSync()) return p;
    return null;
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    final p = prefs.getString('my_photo');
    if (p != null) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
    await prefs.remove('my_photo');
  }

  /// انتخاب از گالری → کراپ مربعی → ذخیره و همگام‌سازی با پروفایل خودم
  static Future<String?> pickAndSave(BuildContext context) async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 2048, imageQuality: 92);
    if (x == null) return null;
    // کادر عکس: کاربر ناحیهٔ دلخواه را انتخاب می‌کند (انصراف = بدون تغییر)
    final cropped = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => CropScreen(filePath: x.path)),
    );
    if (cropped == null || cropped.isEmpty) return null;
    final dir = await getApplicationDocumentsDirectory();
    final dest = File('${dir.path}/my_photo.jpg');
    await File(cropped).copy(dest.path);
    try {
      File(cropped).deleteSync();
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('my_photo', dest.path);
    // همگام‌سازی برای نمایش به دیگر اعضا
    try {
      final pid = Session.myId;
      if (pid.isNotEmpty) {
        final bytes = await dest.readAsBytes();
        final name = 'photo_$pid.jpg';
        final syncPath = await ChatService.mediaPath(name);
        await File(syncPath).writeAsBytes(bytes);
        // برچسب مالکیت: فایل رسانه متعلق به همین pid است
        try {
          await File('$syncPath.owner').writeAsString(pid);
        } catch (_) {}
        await ChatService.postWithFile('profiles', {
          'id': 'photo_$pid',
          'pid': pid,
          't': DateTime.now().millisecondsSinceEpoch,
        }, bytes, name);
      }
    } catch (_) {}
    return dest.path;
  }
}

class MyAvatar extends StatelessWidget {
  final double radius;
  final String letter;
  final double letterSize;
  const MyAvatar(
      {super.key,
      required this.radius,
      required this.letter,
      this.letterSize = 18});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: ProfilePhoto.path(),
      builder: (ctx, snap) {
        final p = snap.data;
        if (p != null) {
          return CircleAvatar(
            radius: radius,
            backgroundColor: Colors.white.withOpacity(0.25),
            backgroundImage: FileImage(File(p)),
          );
        }
        return CircleAvatar(
          radius: radius,
          backgroundColor: Colors.white.withOpacity(0.2),
          child: Text(letter,
              style: TextStyle(
                  color: Colors.white,
                  fontSize: letterSize,
                  fontWeight: FontWeight.bold)),
        );
      },
    );
  }
}
