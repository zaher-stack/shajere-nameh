import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'crypto.dart';

Future<String> chatTopic(String channel) async {
  final mac = await Hmac.sha256().calculateMac(
        utf8.encode('bgb:$channel'),
        secretKey: SecretKey(utf8.encode(kAppSecret)),
      );
  final hex = mac.bytes
      .take(12)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return 'bgb2-$hex';
}

class ChatService {
  static Future<bool> post(String channel, Map<String, dynamic> payload) async {
    try {
      final clear = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
      final encBlob = await encryptBundle(clear, kAppSecret);
      final body = 'BGB1:${base64Encode(encBlob)}';
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      final req = await client
          .postUrl(Uri.parse('https://ntfy.sh/${await chatTopic(channel)}'));
      req.headers.set('Title', 'BGB');
      req.write(body);
      final resp = await req.close().timeout(const Duration(seconds: 15));
      await resp.drain().catchError((_) {});
      client.close();
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> postWithFile(String channel, Map<String, dynamic> payload,
      List<int> bytes, String filename) async {
    try {
      final clear = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
      final encBlob = await encryptBundle(clear, kAppSecret);
      final body = 'BGB1:${base64Encode(encBlob)}';
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      final req = await client
          .postUrl(Uri.parse('https://ntfy.sh/${await chatTopic(channel)}'));
      req.headers.set('Title', 'BGB');
      req.headers.set('Filename', filename);
      req.headers.set('Message', body);
      req.headers.contentLength = bytes.length;
      req.add(bytes);
      final resp = await req.close().timeout(const Duration(seconds: 30));
      await resp.drain().catchError((_) {});
      client.close();
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<String> mediaPath(String name) async {
    final dir = await getApplicationDocumentsDirectory();
    final media = Directory('${dir.path}/media');
    if (!media.existsSync()) media.createSync(recursive: true);
    return '${media.path}/$name';
  }

  static Future<String?> ensureMedia(String? localName, String? url) async {
    if (localName == null || localName.isEmpty) return null;
    final path = await mediaPath(localName);
    if (File(path).existsSync()) return path;
    if (url == null || url.isEmpty) return null;
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
      final req = await client.getUrl(Uri.parse(url));
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) {
        client.close();
        return null;
      }
      final bytes = await resp.fold<List<int>>(
          <int>[], (acc, chunk) => acc..addAll(chunk));
      client.close();
      await File(path).writeAsBytes(bytes);
      return path;
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> poll(String channel,
      {int sinceHours = 24 * 30}) async {
    try {
      final since = DateTime.now()
              .subtract(Duration(hours: sinceHours))
              .millisecondsSinceEpoch ~/
          1000;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      final req = await client.getUrl(Uri.parse(
          'https://ntfy.sh/${await chatTopic(channel)}/json?poll=1&since=$since'));
      final resp = await req.close().timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        client.close();
        return [];
      }
      final body = await resp
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      client.close();
      final out = <Map<String, dynamic>>[];
      for (final line in body.split('\n')) {
        if (line.trim().isEmpty) continue;
        try {
          final j = jsonDecode(line) as Map<String, dynamic>;
          if (j['event'] != 'message') continue;
          final msg = (j['message'] ?? '') as String;
          if (!msg.startsWith('BGB1:')) continue;
          final blob = base64Decode(msg.substring(5));
          final clear = await decryptBundle(Uint8List.fromList(blob), kAppSecret);
          if (clear == null) continue;
          final meta =
              jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
          final att = j['attachment'];
          if (att is Map && att['url'] != null) {
            meta['aurl'] = '${att['url']}';
          }
          out.add(meta);
        } catch (_) {}
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> loadLocal(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveLocal(
      String key, List<Map<String, dynamic>> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(items));
  }

  static Future<List<Map<String, dynamic>>> syncLatest(
      String channel, String key, String idField) async {
    final local = await loadLocal(key);
    // به‌روزرسانی تدریجی: از نزدیک‌ترین پیام ذخیره‌شده (با ۶ ساعت هم‌پوشانی)
    // تا حداکثر ۳۰ روز — به‌جای دانلود کل بازه در هر بار.
    var sinceHours = 24 * 30;
    if (local.isNotEmpty) {
      var newest = 0;
      for (final m in local) {
        final t = ((m['t'] ?? 0) as num).toInt();
        if (t > newest) newest = t;
      }
      final ageH =
          (DateTime.now().millisecondsSinceEpoch - newest) / 3600000;
      final h = (ageH + 6).ceil();
      if (h >= 1 && h < sinceHours) sinceHours = h;
    }
    final fresh = await poll(channel, sinceHours: sinceHours);
    final best = <String, Map<String, dynamic>>{};
    for (final m in [...local, ...fresh]) {
      final id = '${m[idField]}';
      if (id.isEmpty) continue;
      final prev = best[id];
      if (prev == null ||
          ((m['t'] ?? 0) as num) >= ((prev['t'] ?? 0) as num)) {
        best[id] = m;
      }
    }
    final merged = best.values.toList()
      ..sort((a, b) => ((b['t'] ?? 0) as num).compareTo((a['t'] ?? 0) as num));
    final capped = merged.take(500).toList();
    await saveLocal(key, capped);
    return capped;
  }

  static Future<List<Map<String, dynamic>>> sync(
      String channel, String key, String idField) async {
    final local = await loadLocal(key);
    final fresh = await poll(channel);
    final seen = <String>{};
    final merged = <Map<String, dynamic>>[];
    for (final m in [...fresh, ...local]) {
      final id = '${m[idField]}';
      if (id.isEmpty || seen.contains(id)) continue;
      seen.add(id);
      merged.add(m);
    }
    merged.sort((a, b) => ((b['t'] ?? 0) as num).compareTo((a['t'] ?? 0) as num));
    final capped = merged.take(500).toList();
    await saveLocal(key, capped);
    return capped;
  }
}
