import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'chat_transport.dart';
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
  /// ارسال پیام با اولویت WebSocket بلادرنگ، سپس fallback به ntfy.sh
  /// و در صورت قطعی اینترنت ذخیره در صف آفلاین (Outbox).
  static Future<bool> post(String channel, Map<String, dynamic> payload) async {
    // ۱) مسیر سریع WebSocket (در صورت پیکربندی سرور)
    if (WsChatTransport.instance.isConnected) {
      final wsOk = await WsChatTransport.instance.sendEncrypted(channel, payload);
      if (wsOk) return true;
    }

    // ۲) مسیر سازگار فعلی (ntfy.sh با رمزنگاری E2EE)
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

  /// ارسال Optimistic: در صورت شکست موقت شبکه، در صف آفلاین قرار می‌گیرد
  /// و به محض اتصال مجدد به‌صورت خودکار ارسال می‌شود.
  static Future<bool> postOrQueue(
      String channel, Map<String, dynamic> payload) async {
    final ok = await post(channel, payload);
    if (!ok) {
      await OutboxQueue.enqueue(channel, payload);
    }
    return ok;
  }

  /// حذف واقعی پیام روی سرور — برای همهٔ دستگاه‌ها محو می‌شود و هیچ ردی نمی‌ماند
  static Future<bool> requestDelete(String channel, String msgKey) async {
    if (msgKey.isEmpty || channel.isEmpty || channel == 'local') return false;
    // ۱) مسیر WebSocket (بلادرنگ)
    if (WsChatTransport.instance.isConnected) {
      WsChatTransport.instance.sendDelete(channel, msgKey);
      return true;
    }
    // ۲) مسیر REST در صورت قطعی WebSocket
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null) {
      try {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10);
        final req = await client.deleteUrl(Uri.parse(
            '$apiBase/api/channels/${Uri.encodeComponent(channel)}/messages/${Uri.encodeComponent(msgKey)}'));
        final resp = await req.close().timeout(const Duration(seconds: 12));
        await resp.drain().catchError((_) {});
        client.close();
        return resp.statusCode == 200;
      } catch (_) {}
    }
    return false;
  }

  /// ارسال واکنش (Emoji Reaction) به‌صورت رویداد همگام‌سازی‌شده
  static Future<bool> postReaction({
    required String channel,
    required String msgKey,
    required String emoji,
    required String userId,
    required bool active,
  }) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return post(channel, {
      'ty': 'react',
      'k': 'rx_${msgKey}_${userId}_$ts',
      'target': msgKey,
      'em': emoji,
      'on': active ? 1 : 0,
      'i': userId,
      't': ts,
    });
  }

  /// ارسال رأی برای نظرسنجی داخل گفتگو (متفاوت از رأی‌گیری شورا)
  static Future<bool> postPollVote({
    required String channel,
    required String pollKey,
    required String optionId,
    required String userId,
  }) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return post(channel, {
      'ty': 'pvote',
      'k': 'pv_${pollKey}_$userId',
      'target': pollKey,
      'opt': optionId,
      'i': userId,
      't': ts,
    });
  }

  /// اعلام سنجاق‌کردن/برداشتن سنجاق یک پیام برای همه‌ی اعضا
  static Future<bool> postPin({
    required String channel,
    required String? msgKey,
    required String userId,
    required String preview,
  }) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return post(channel, {
      'ty': 'pin',
      'k': 'pin_${channel}_$ts',
      'target': msgKey ?? '',
      'x': preview,
      'i': userId,
      't': ts,
    });
  }

  static Future<bool> postWithFile(String channel, Map<String, dynamic> payload,
      List<int> bytes, String filename) async {
    // ۱) اگر سرور اختصاصی فایل فعال باشد، آپلود مستقیم روی سرور خودمان
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null) {
      try {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 12);
        final req = await client.postUrl(Uri.parse(
            '$apiBase/api/media?ch=${Uri.encodeComponent(channel)}&name=${Uri.encodeComponent(filename)}'));
        req.headers.set('Content-Type', 'application/octet-stream');
        req.contentLength = bytes.length;
        req.add(bytes);
        final resp = await req.close().timeout(const Duration(seconds: 40));
        final respText = await resp.transform(utf8.decoder).join();
        client.close();
        if (resp.statusCode == 200 || resp.statusCode == 201) {
          final j = jsonDecode(respText) as Map<String, dynamic>;
          final url = '${j['url'] ?? ''}';
          if (url.isNotEmpty) {
            payload['aurl'] = url;
            return await post(channel, payload);
          }
        }
      } catch (_) {}
    }

    // ۲) fallback سازگار به ntfy.sh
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
      req.contentLength = bytes.length;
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
    // ۱) در صورت اتصال به سرور اختصاصی، دریافت تاریخچه از API سریع
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null) {
      try {
        final sinceMs = DateTime.now()
            .subtract(Duration(hours: sinceHours))
            .millisecondsSinceEpoch;
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 8);
        final req = await client.getUrl(Uri.parse(
            '$apiBase/api/channels/${Uri.encodeComponent(channel)}/messages?since=$sinceMs&limit=200'));
        final resp = await req.close().timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200) {
          final body = await resp.transform(utf8.decoder).join();
          client.close();
          final j = jsonDecode(body) as Map<String, dynamic>;
          final rows = (j['messages'] as List?) ?? const [];
          final out = <Map<String, dynamic>>[];
          for (final row in rows) {
            if (row is! Map) continue;
            final enc = '${row['body'] ?? ''}';
            if (!enc.startsWith('BGB1:')) continue;
            try {
              final blob = base64Decode(enc.substring(5));
              final clear = await decryptBundle(Uint8List.fromList(blob), kAppSecret);
              if (clear == null) continue;
              final meta = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
              if (row['seq'] != null) meta['seq'] = row['seq'];
              if (row['aurl'] != null) meta['aurl'] = '${row['aurl']}';
              if ('${meta['dl'] ?? 0}' == '1') {
                // پیام حذف‌شده نباید هیچ اثری داشته باشد — ردیف قدیمی را کامل پاک کن
                WsChatTransport.instance
                    .sendDelete(channel, '${meta['k'] ?? ''}');
                continue;
              }
              out.add(meta);
            } catch (_) {}
          }
          if (out.isNotEmpty) return out;
        } else {
          client.close();
        }
      } catch (_) {}
    }

    // ۲) fallback سازگار به ntfy.sh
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
          if ('${meta['dl'] ?? 0}' == '1') continue; // بدون اثر از پیام حذف‌شده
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

  static Future<List<Map<String, dynamic>>> mergeAndSaveLocal(
      String key, String idField, List<Map<String, dynamic>> incoming) async {
    final local = await loadLocal(key);
    final best = <String, Map<String, dynamic>>{};
    for (final m in [...local, ...incoming]) {
      final id = '${m[idField] ?? ''}';
      if (id.isEmpty) continue;
      final prev = best[id];
      if (prev == null ||
          ((m['t'] ?? 0) as num) >= ((prev['t'] ?? 0) as num)) {
        best[id] = m;
      }
    }
    final merged = best.values.toList()
      ..sort((a, b) => ((b['t'] ?? 0) as num).compareTo((a['t'] ?? 0) as num));
    final capped = merged.take(600).toList();
    await saveLocal(key, capped);
    return capped;
  }

  static Future<List<Map<String, dynamic>>> syncLatest(
      String channel, String key, String idField) async {
    final local = await loadLocal(key);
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
    return mergeAndSaveLocal(key, idField, fresh);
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
    final capped = merged.take(600).toList();
    await saveLocal(key, capped);
    return capped;
  }
}
