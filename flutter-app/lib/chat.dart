import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'net_client.dart';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'chat_db.dart';
import 'media_download.dart';
import 'chat_transport.dart';
import 'crypto.dart';
import 'server_clock.dart';
import 'session.dart';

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

typedef SendAttempt = Future<SendOutcome> Function(
    String channel, Map<String, dynamic> payload);

enum PersistSendStatus {
  confirmed,
  retryPending,
  permanentlyFailed,
  persistFailed,
}

class PersistSendResult {
  final PersistSendStatus status;
  final String errorCode;
  const PersistSendResult(this.status, this.errorCode);
  bool get confirmed => status == PersistSendStatus.confirmed;
  bool get retryPending => status == PersistSendStatus.retryPending;
  bool get permanentlyFailed =>
      status == PersistSendStatus.permanentlyFailed;
  bool get persistFailed => status == PersistSendStatus.persistFailed;
}

class ChatService {
  /// ارسال پیام با اولویت WebSocket بلادرنگ از سرور خودمان؛
  /// در صورت قطعی، در صف آفلاین (Outbox) می‌ماند.
  static const Set<String> _silentTypes = {
    'seen', 'call_log', 'react', 'pvote', 'pin', 'pres', 'del', 'sess',
    'fund', 'req', 'pay', 'election', 'ch', 'crq', 'contact', 'blk', 'prof',
  };

  static bool _flushSenderRegistered = false;

  /// مسیر flush صف: همان postOutcome (WS با fallback به REST) تا پیام روی
  /// سوکت زامبی هم از مسیر REST تحویل شود، نه فقط WebSocket.
  static void _ensureFlushSender() {
    if (_flushSenderRegistered) return;
    _flushSenderRegistered = true;
    WsChatTransport.instance.flushSender = postOutcome;
  }

  static Future<SendOutcome> postOutcome(
      String channel, Map<String, dynamic> payload,
      {bool noPush = false}) async {
    final ty = '${payload['ty'] ?? ''}';
    final silent = noPush || (ty.isNotEmpty && _silentTypes.contains(ty));
    // ۱) اتصال مستقیم WebSocket
    if (WsChatTransport.instance.isConnected) {
      final r = await WsChatTransport.instance
          .sendEncrypted(channel, payload, noPush: silent);
      if (r.ok || r.permanent) return r;
      // شکست گذرا (timeout/سوکت زامبی) → مسیر REST پشتیبان
    }
    // ۲) مسیر REST پشتیبان (اگر WS وصل نبود یا ack نرسید)
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null) {
      try {
        final clear = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
        final enc = await encryptBundle(clear, kAppSecret);
        final body = 'BGB1:${base64Encode(enc)}';
        final resp = await Net.client.post(
              Uri.parse(
                  '$apiBase/channels/${Uri.encodeComponent(channel)}/messages'),
              headers: Session.authHeaders(jsonContent: true),
              body: jsonEncode({
                // شناسهٔ پایدار: k برای پیام، id برای رسید/حضور/تنظیمات — جلوی ردیف تکراری سرور را می‌گیرد
                'id': payload['k'] ?? payload['id'] ?? '',
                'body': body,
                if (payload['aurl'] != null && '${payload['aurl']}'.isNotEmpty)
                  'aurl': '${payload['aurl']}',
                // نام نمایشی فرستنده برای عنوان اعلان پس‌زمینه (متن پیام رمز است و نمی‌رود)
                if ('${payload['n'] ?? ''}'.isNotEmpty)
                  'pn': ('${payload['n']}').length > 60 ? '${payload['n']}'.substring(0, 60) : '${payload['n']}',
                't': payload['t'] ?? ServerClock.nowMs(),
                if (silent) 'no_push': true,
              }),
            )
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200 || resp.statusCode == 201) {
          WsChatTransport.instance.markHttpOk();
          return const SendOutcome.ok();
        }
        if (resp.statusCode == 401 || resp.statusCode == 403) {
          var code = 'forbidden_${resp.statusCode}';
          try {
            final j = jsonDecode(resp.body);
            code = '${j['error'] ?? code}';
          } catch (_) {}
          return sendOutcomeForErrorCode(code);
        }
        return const SendOutcome.transportFail();
      } catch (_) {}
    }
    // شکست گذرا: فراخواننده پیام را در صف نگه می‌دارد و retry می‌شود
    return const SendOutcome.transportFail();
  }

  static Future<bool> post(String channel, Map<String, dynamic> payload,
      {bool noPush = false}) async {
    return (await postOutcome(channel, payload, noPush: noPush)).ok;
  }

  /// گام ۱ از persist-before-send: ذخیرهٔ پایدار پیام در Outbox، پیش از
  /// هر تلاش ارسال. برمی‌گرداند uid رکورد صف، '' اگر صف پر است (پیام
  /// پذیرفته نمی‌شود و فراخواننده باید متن کاربر را حفظ کند)، یا null اگر
  /// payload شناسهٔ پایدار (k) ندارد و ذاتاً صف‌پذیر نیست.
  static Future<String?> persistForSend(
      String channel, Map<String, dynamic> payload) async {
    _ensureFlushSender();
    final cid = '${payload['k'] ?? ''}';
    if (cid.isEmpty) return null;
    return OutboxQueue.enqueue(channel, payload);
  }

  /// گام ۲: تلاش ارسال پس از persist. حذف از صف فقط پس از تأیید سرور؛
  /// خطای دائمی → وضعیت failed در صف؛ شکست گذرا → ماندن در صف برای retry.
  static Future<PersistSendResult> deliverAfterPersisted(
      String channel, Map<String, dynamic> payload,
      {String? queueUid, SendAttempt? sender}) async {
    _ensureFlushSender();
    final attempt = sender ?? postOutcome;
    SendOutcome outcome;
    try {
      outcome = await attempt(channel, payload);
    } catch (_) {
      outcome = const SendOutcome.transportFail();
    }
    if (outcome.ok) {
      if (queueUid != null && queueUid.isNotEmpty) {
        await OutboxQueue.removeByUid(queueUid);
      }
      return const PersistSendResult(PersistSendStatus.confirmed, '');
    }
    if (outcome.permanent) {
      if (queueUid != null && queueUid.isNotEmpty) {
        await OutboxQueue.markFailedByUid(queueUid, outcome.errorCode);
      }
      return PersistSendResult(
          PersistSendStatus.permanentlyFailed, outcome.errorCode);
    }
    return PersistSendResult(PersistSendStatus.retryPending, outcome.errorCode);
  }

  /// persist-before-send کامل: اول ذخیرهٔ پایدار، بعد تلاش ارسال.
  /// در هیچ مسیر خطایی پیامِ پذیرفته‌شده بی‌صدا حذف نمی‌شود.
  static Future<PersistSendResult> postOrQueuePersisted(
      String channel, Map<String, dynamic> payload,
      {SendAttempt? sender}) async {
    final queueUid = await persistForSend(channel, payload);
    if (queueUid == '') {
      return const PersistSendResult(
          PersistSendStatus.persistFailed, 'outbox_full');
    }
    return deliverAfterPersisted(channel, payload,
        queueUid: queueUid, sender: sender);
  }

  /// سازگاری با فراخواننده‌های قبلی: true فقط یعنی «سرور تأیید کرد».
  /// در شکست گذرا پیام در صف می‌ماند؛ در خطای دائمی با وضعیت failed می‌ماند.
  static Future<bool> postOrQueue(
      String channel, Map<String, dynamic> payload) async {
    return (await postOrQueuePersisted(channel, payload)).confirmed;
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
        final resp = await Net.client.delete(
              Uri.parse(
                  '$apiBase/channels/${Uri.encodeComponent(channel)}/messages/${Uri.encodeComponent(msgKey)}'),
              headers: Session.authHeaders(),
            )
            .timeout(const Duration(seconds: 12));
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

  // ===== مجوزهای رسانه/تماس گروهی (از سرور) — پیش‌فرض باز (اجازه) تا وقتی خوانده نشده =====
  static Map<String, bool>? _mediaPolicy;
  static int _mediaPolicyAtMs = 0;
  static bool mediaCan(String cat) => _mediaPolicy?[cat] ?? true;
  static Future<void> refreshMediaPolicy() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_mediaPolicy != null && now - _mediaPolicyAtMs < 5 * 60 * 1000) return;
    _mediaPolicyAtMs = now;
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) return;
    try {
      final resp = await Net.client
          .get(Uri.parse('$apiBase/media-policy'), headers: Session.authHeaders())
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        final p = (j['policy'] as Map?)?.cast<String, bool>();
        if (p != null) _mediaPolicy = p;
      }
    } catch (_) {}
  }

  static Future<String?> postWithFileUrl(
      String channel,
      Map<String, dynamic> payload,
      List<int> bytes,
      String filename) async {
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null) {
      try {
        final resp = await Net.client.post(
              Uri.parse(
                  '$apiBase/media?ch=${Uri.encodeComponent(channel)}&name=${Uri.encodeComponent(filename)}'),
              body: bytes,
              headers: {
                'Content-Type': 'application/octet-stream',
                ...Session.authHeaders(),
              },
            )
            .timeout(const Duration(seconds: 40));
        if (resp.statusCode == 200 || resp.statusCode == 201) {
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          final url = '${j['url'] ?? ''}';
          if (url.isNotEmpty) {
            payload['aurl'] = url;
            final ok = await post(channel, payload);
            if (ok) return url;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  static Future<bool> postWithFile(String channel, Map<String, dynamic> payload,
      List<int> bytes, String filename) async {
    return (await postWithFileUrl(channel, payload, bytes, filename)) != null;
  }

  /// ذخیره‌سازی bytes برای پیام‌های رسانه‌ای محلی (به‌ویژه صوت ضبط‌شده در وب)
  /// تا ریپلی مستقیم بدون احتیاج به آدرس سرور صورت گیرد.
  static final Map<String, List<int>> _localMediaBytes = {};

  static void rememberLocalMediaBytes(String name, List<int> bytes) {
    if (name.isEmpty || bytes.isEmpty) return;
    _localMediaBytes[name] = bytes;
    // نگهداری در أوانہ تا حد متعارف جلوگیری از تمام شدن حافظه.
    if (_localMediaBytes.length > 120) {
      _localMediaBytes.remove(_localMediaBytes.keys.first);
    }
  }

  /// ساخت URL blob از bytes ذخیره‌شده برای پردازش در مرورگر (وب).
  static String? _blobUrlFor(String name) {
    final bytes = _localMediaBytes[name];
    if (bytes == null || bytes.isEmpty) return null;
    final ln = name.toLowerCase();
    final mime = ln.endsWith('.m4a')
        ? 'audio/mp4'
        : (ln.endsWith('.mp3')
            ? 'audio/mpeg'
            : (ln.endsWith('.webm')
                ? 'audio/webm'
                : (ln.endsWith('.ogg') || ln.endsWith('.opus')
                    ? 'audio/ogg'
                    : 'application/octet-stream')));
    return blobUrlForBytes(bytes, mime: mime);
  }

  static Future<String> mediaPath(String name) async {
    if (kIsWeb) return '';
    final dir = await getApplicationDocumentsDirectory();
    final media = Directory('${dir.path}/media');
    if (!media.existsSync()) media.createSync(recursive: true);
    return '${media.path}/$name';
  }

  static Future<String?> ensureMedia(String? localName, String? url) async {
    if (localName == null || localName.isEmpty) return null;
    // در وب: ابتدا bytes محلی ذخیره‌شده را بررسی کن؛ سپس آدرس شبکه.
    if (kIsWeb) {
      if (_localMediaBytes.containsKey(localName)) return _blobUrlFor(localName);
      return (url == null || url.isEmpty) ? null : url;
    }
    final path = await mediaPath(localName);
    if (File(path).existsSync()) return path;
    if (url == null || url.isEmpty) return null;
    try {
      final resp = await Net.client.get(Uri.parse(url))
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return null;
      await File(path).writeAsBytes(resp.bodyBytes);
      return path;
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> poll(String channel,
      {int sinceHours = 24 * 30, int limit = 200, int? sinceMsOverride}) async {
    // ۱) در صورت اتصال به سرور اختصاصی، دریافت تاریخچه از API سریع
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null) {
      try {
        final sinceMs = sinceMsOverride ??
            (ServerClock.nowMs() - Duration(hours: sinceHours).inMilliseconds);
        final resp = await Net.client.get(
              Uri.parse(
                  '$apiBase/channels/${Uri.encodeComponent(channel)}/messages?since=$sinceMs&limit=$limit'),
              headers: Session.authHeaders(),
            )
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200) {
          WsChatTransport.instance.markHttpOk();
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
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
          // سرور مرجع ماست — حتی اگر خالی بود همان را برمی‌گردانیم
          return out;
        }
        return [];
      } catch (_) {}
    }
    // بدون ntfy — هیچ پیامی از مسیر دیگری برنمی‌گردد (جلوگیری از اعلان تکراری)
    return [];
  }

  // کش درون‌حافظه + نوشتن تجمیعی (debounce 250ms) روی پایگاه‌دادهٔ محلی
  // (SQLite روی اندروید/iOS، IndexedDB روی وب، با پشتیبان SharedPreferences)
  // تا با هر پیام جدید، کل ۶۰۰ پیام بی‌دلیل از دیسک خوانده/jsonDecode/بازنویسی نشود.
  static final Map<String, List<Map<String, dynamic>>> _localCache = {};
  static final Map<String, Timer> _flushTimers = {};

  @visibleForTesting
  static void resetMemoryCacheForTesting() {
    for (final t in _flushTimers.values) {
      t.cancel();
    }
    _flushTimers.clear();
    _localCache.clear();
  }

  static Future<List<Map<String, dynamic>>> loadLocal(String key) async {
    final cached = _localCache[key];
    if (cached != null) {
      return cached.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    // ۱) خواندن از پایگاه‌دادهٔ جدید (SQLite / IndexedDB)
    final dbRows = await ChatDb.backend.readBucket(key);
    if (dbRows != null) {
      _localCache[key] = dbRows;
      return dbRows.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    // ۲) مهاجرت بدون‌اتلاف از SharedPreferences قدیمی (فقط یک‌بار برای هر سطل)
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) {
      _localCache[key] = const [];
      return [];
    }
    try {
      final list = (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _localCache[key] = list;
      if (await ChatDb.backend.isAvailable) {
        final migrated = await ChatDb.backend.replaceBucket(key, list);
        if (migrated) {
          // تنها پس از اطمینان از ثبت کامل در پایگاه‌دادهٔ جدید کلید قدیمی حذف می‌شود
          await prefs.remove(key);
        }
      }
      return list.map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _persistLocalNow(
      String key, List<Map<String, dynamic>> snapshot) async {
    final ok = await ChatDb.backend.replaceBucket(key, snapshot);
    if (ok) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(snapshot));
  }

  static Future<void> saveLocal(
      String key, List<Map<String, dynamic>> items,
      {bool immediate = false}) async {
    final snapshot = items.map((e) => Map<String, dynamic>.from(e)).toList();
    _localCache[key] = snapshot;
    _flushTimers.remove(key)?.cancel();
    if (immediate || key == 'local_notes') {
      await _persistLocalNow(key, snapshot);
      return;
    }
    _flushTimers[key] = Timer(const Duration(milliseconds: 250), () {
      _flushTimers.remove(key);
      final latest = _localCache[key];
      if (latest != null) {
        unawaited(_persistLocalNow(key, latest));
      }
    });
  }

  static Future<bool> deleteLocalMessage(
      String key, String idField, String msgId) async {
    if (msgId.isEmpty) return false;
    final local = await loadLocal(key);
    final next = local.where((m) => '${m[idField] ?? ''}' != msgId).toList();
    _localCache[key] = next;
    _flushTimers.remove(key)?.cancel();
    final ok = await ChatDb.backend.deleteMessage(key, msgId);
    if (ok) return true;
    await _persistLocalNow(key, next);
    return true;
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
    _localCache[key] = capped;
    // اگر یک نوشتن جایگزینی معوق (مثلاً حذف پیام) در صف بود، ابتدا آن را تخلیه کن
    // تا سطرهای حذف‌شده هرگز با upsert افزایشی بازنگردند.
    final pendingTimer = _flushTimers.remove(key);
    if (pendingTimer != null) {
      pendingTimer.cancel();
      await _persistLocalNow(key, capped);
      return capped;
    }
    // مسیر سریع افزایشی: در SQLite تنها سطرهای ورودی نوشته می‌شوند (بدون بازنویسی کل ۶۰۰ پیام)
    if (incoming.isNotEmpty &&
        await ChatDb.backend.upsertMessages(key, idField, incoming, maxItems: 600)) {
      return capped;
    }
    await saveLocal(key, capped);
    return capped;
  }

  static Future<List<Map<String, dynamic>>> syncLatest(
      String channel, String key, String idField,
      {int defaultSinceHours = 24 * 30, int limit = 200}) async {
    final local = await loadLocal(key);
    int? sinceMsOverride;
    if (local.isNotEmpty) {
      var newest = 0;
      for (final m in local) {
        final t = ((m['t'] ?? 0) as num).toInt();
        if (t > newest) newest = t;
      }
      if (newest > 0) {
        // فقط پیام‌های جدیدتر از آخرین پیام محلی با هم‌پوشانی ۵ دقیقه‌ای (جلوگیری از دانلود تکراری)
        final candidate = newest - 5 * 60 * 1000;
        final floor =
            ServerClock.nowMs() - Duration(hours: defaultSinceHours).inMilliseconds;
        sinceMsOverride = candidate > floor ? candidate : floor;
      }
    }
    final fresh = await poll(
      channel,
      sinceHours: defaultSinceHours,
      limit: limit,
      sinceMsOverride: sinceMsOverride,
    );
    if (fresh.isEmpty && local.isNotEmpty) return local;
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
