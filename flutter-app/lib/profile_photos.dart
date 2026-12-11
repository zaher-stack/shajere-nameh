import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'chat.dart';
import 'session.dart';
import 'theme.dart';

/// عکس پروفایل کاربران — همگام‌سازی از طریق کانال profiles
class ProfilePhotos {
  static final Map<String, String> _urls = {};
  static final Map<String, String> _local = {};
  static final Map<String, Future<String?>> _futures = {};
  static bool loaded = false;

  static Future<void> load() async {
    try {
      final list = await ChatService.syncLatest('profiles', 'profiles_cache', 'id');
      for (final m in list) {
        final pid = '${m['pid'] ?? ''}';
        final aurl = '${m['aurl'] ?? ''}';
        if (pid.isNotEmpty && aurl.isNotEmpty) _urls[pid] = aurl;
      }
      loaded = true;
    } catch (_) {}
  }

  static Future<String?> pathFor(String pid, {bool fetch = true}) {
    final cached = _futures[pid];
    if (cached != null) return cached;
    final fut = _pathFor(pid, fetch: fetch);
    _futures[pid] = fut;
    return fut;
  }

  static Future<String?> _pathFor(String pid, {bool fetch = true}) async {
    if (pid.isEmpty) return null;
    if (_local.containsKey(pid)) {
      final p = _local[pid]!;
      return File(p).existsSync() ? p : null;
    }
    final name = 'photo_$pid.jpg';
    final path = await ChatService.mediaPath(name);
    if (File(path).existsSync()) {
      _local[pid] = path;
      return path;
    }
    if (!fetch) return null;
    final url = _urls[pid];
    if (url == null || url.isEmpty) return null;
    final got = await ChatService.ensureMedia(name, url);
    if (got != null) _local[pid] = got;
    return got;
  }

  static Future<void> setMyPhoto() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 512, imageQuality: 80);
    if (x == null) return;
    final bytes = await File(x.path).readAsBytes();
    final pid = Session.myId;
    if (pid.isEmpty) return;
    final name = 'photo_$pid.jpg';
    final dest = await ChatService.mediaPath(name);
    await File(dest).writeAsBytes(bytes);
    _local[pid] = dest;
    _futures.remove(pid);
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
        final p = snap.data;
        if (p != null) {
          return CircleAvatar(
            radius: radius,
            backgroundColor: Brand.teal.withOpacity(0.15),
            backgroundImage: FileImage(File(p)),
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
