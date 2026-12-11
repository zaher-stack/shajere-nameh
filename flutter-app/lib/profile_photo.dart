import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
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

  static Future<String?> pickAndSave() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 1024, imageQuality: 85);
    if (x == null) return null;
    final dir = await getApplicationDocumentsDirectory();
    final dest = File('${dir.path}/my_photo.jpg');
    await File(x.path).copy(dest.path);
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
