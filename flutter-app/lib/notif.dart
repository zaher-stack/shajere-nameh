import 'dart:async';
import 'i18n.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'net_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'channels.dart';
import 'app_secret.dart';
import 'chat.dart';
import 'chat_transport.dart';
import 'session.dart';
import 'funds.dart';
import 'notif_stub.dart'
    if (dart.library.js_interop) 'notif_web.dart' as notif_platform;

/// سکوت/باصدا برای کانال‌ها، گروه‌ها و اشخاص
class MuteStore {
  static Set<String> ids = {};

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('muted') ?? '[]';
    try {
      ids = Set<String>.from(
          (jsonDecode(raw) as List).map((e) => '$e'));
    } catch (_) {
      ids = {};
    }
  }

  static Future<void> toggle(String id) async {
    if (id.isEmpty) return;
    if (ids.contains(id)) {
      ids.remove(id);
    } else {
      ids.add(id);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('muted', jsonEncode(ids.toList()));
  }

  static bool isMuted(String id) => ids.contains(id);
}

/// رویداد سراسری تغییر داده‌های چت — هر صفحه‌ای که نشان/فهرست نشان می‌دهد
/// گوش می‌دهد و به‌روز می‌شود، بدون اینکه لازم باشد وارد آن صفحه شود
class AppEvents {
  static final ValueNotifier<int> chatVersion = ValueNotifier(0);
  static void bump() {
    chatVersion.value++;
    unawaited(Unread.refreshTotal());
  }
}

/// نوتیفیکیشن و نشان خوانده‌نشده‌ها
class NotifService {
  static bool enabled = true;
  static bool sound = true;
  static Timer? _timer;
  static Timer? _pollDebounce;
  static StreamSubscription<dynamic>? _rtSub;
  static final Map<String, int> _lastNotified = {};
  static final Set<String> _notifiedKeys = {}; // شناسه پیام‌های اعلان‌شده — هیچ تکراری نباید برود
  static bool _inited = false;
  static String? activeChannel;
  static final Map<String, int> _lastShownByChannel = {};
  static const int _notifCooldownMs = 25 * 1000;
  static final _plugin = FlutterLocalNotificationsPlugin();

  // ── پیام‌های انباشتهٔ هر گفتگو (نمایش پشته‌ای در نوتیف، مثل تلگرام) ──
  static final Map<String, List<Map<String, Object>>> _inbox = {};
  static const String _inboxPrefsKey = 'notif_inbox_v1';

  /// گیرندهٔ کلیک روی نوتیفیکیشن — HomeShell آن را ثبت می‌کند تا دقیقاً همان
  /// گفتگو باز شود. اگر برنامه تازه با کلیک نوتیف باز شده باشد و هنوز ثبت
  /// نشده باشد، در [pendingPayload] می‌ماند تا در اولین فریم مصرف شود.
  static void Function(String payload)? onTapPayload;
  static String? pendingPayload;

  /// ساخت payload کلیک نوتیف: کانال + (اختیاری) همتای چت خصوصی.
  static String payloadFor(String channel, String peer) =>
      Uri(scheme: 'bgbopen', host: 'chat', queryParameters: {
        'c': channel,
        if (peer.isNotEmpty) 'u': peer,
      }).toString();

  static void _handleTapPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    queuePayload(payload);
  }

  static const String _kPendingPayload = 'notif_pending_payload_v1';
  static const String _kPendingPayloadTs = 'notif_pending_payload_ts_v1';
  static const int _pendingPayloadTtlMs = 30 * 60 * 1000;

  /// صف‌بندی payload کلیک اعلان برای مصرف پس از آماده‌شدن رابط.
  /// اگر گیرندهٔ کلیک ثبت شده باشد مستقیم صدا زده می‌شود؛ وگرنه payload هم
  /// در حافظه و هم روی دیسک می‌ماند تا در شروع سرد (که سرویس اعلان و
  /// initState صفحهٔ اصلی هم‌زمان بالا می‌آیند) گم نشود.
  static void queuePayload(String payload) {
    if (payload.isEmpty) return;
    final h = onTapPayload;
    if (h != null) {
      h(payload);
      return;
    }
    pendingPayload = payload;
    unawaited(_persistPendingPayload(payload));
  }

  static Future<void> _persistPendingPayload(String payload) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPendingPayload, payload);
      await prefs.setInt(
          _kPendingPayloadTs, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  static Future<void> _clearPersistedPayload() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kPendingPayload);
      await prefs.remove(_kPendingPayloadTs);
    } catch (_) {}
  }

  /// برداشت payload معوق کلیک اعلان (حافظه، وگرنه دیسک) — پس از خواندن
  /// پاک می‌شود تا در شروع‌های بعدی دوباره باز نشود. payloadهای قدیمی‌تر
  /// از سقف اعتبار دور ریخته می‌شوند.
  static Future<String?> takePersistedPayload() async {
    final mem = pendingPayload;
    if (mem != null) {
      pendingPayload = null;
      await _clearPersistedPayload();
      return mem;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final p = (prefs.getString(_kPendingPayload) ?? '').trim();
      final ts = prefs.getInt(_kPendingPayloadTs) ?? 0;
      await prefs.remove(_kPendingPayload);
      await prefs.remove(_kPendingPayloadTs);
      if (p.isEmpty) return null;
      if (DateTime.now().millisecondsSinceEpoch - ts >
          _pendingPayloadTtlMs) {
        return null;
      }
      return p;
    } catch (_) {
      return null;
    }
  }

  /// ورود از مسیر وب (postMessage از Service Worker یا پارامتر ?open=).
  static void handleOpenPayload(String channel, String peer) {
    if (channel.isEmpty) return;
    _handleTapPayload(payloadFor(channel, peer));
  }

  static Future<void> _saveInbox() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_inboxPrefsKey, jsonEncode(_inbox));
    } catch (_) {}
  }

  static void _appendToInbox(String channel, String sender, String body, int ts) {
    final list = _inbox.putIfAbsent(channel, () => <Map<String, Object>>[]);
    list.add(<String, Object>{'s': sender, 'b': body, 't': ts});
    while (list.length > 12) {
      list.removeAt(0);
    }
    unawaited(_saveInbox());
  }

  /// پاک‌کردن اعلان و پیام‌های انباشتهٔ یک گفتگو (وقتی مکالمه باز/خوانده شد).
  static Future<void> clearForChannel(String channel) async {
    if (channel.isEmpty) return;
    final had = _inbox.remove(channel) != null;
    if (had) unawaited(_saveInbox());
    if (kIsWeb) return;
    try {
      await _plugin.cancel(_notifIdForChannel(channel), tag: 'bgb-$channel');
    } catch (_) {}
  }

  static Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    enabled = prefs.getBool('notif_enabled') ?? true;
    sound = prefs.getBool('notif_sound') ?? true;
    // پایدارسازی «آخرین اطلاع‌رسانی‌شدهٔ هر کانال» بین ورودها و اجراها
    try {
      final raw = prefs.getString('notified_map') ?? '{}';
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _lastNotified.clear();
      m.forEach((k, v) {
        if (v is num) _lastNotified[k] = v.toInt();
      });
    } catch (_) {}
    try {
      final rawK = prefs.getString('notified_keys') ?? '[]';
      _notifiedKeys
        ..clear()
        ..addAll((jsonDecode(rawK) as List).map((e) => '$e'));
    } catch (_) {}
    try {
      final rawI = prefs.getString(_inboxPrefsKey) ?? '{}';
      final m = jsonDecode(rawI) as Map<String, dynamic>;
      _inbox.clear();
      m.forEach((k, v) {
        if (v is List) {
          _inbox[k] = v
              .whereType<Map>()
              .map((e) => <String, Object>{
                    's': '${e['s'] ?? ''}',
                    'b': '${e['b'] ?? ''}',
                    't': (e['t'] as num?)?.toInt() ?? 0,
                  })
              .toList();
        }
      });
    } catch (_) {}
  }

  static Future<void> _saveNotified() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('notified_map', jsonEncode(_lastNotified));
      var keys = _notifiedKeys.toList();
      if (keys.length > 800) {
        keys = keys.sublist(keys.length - 800);
        _notifiedKeys
          ..clear()
          ..addAll(keys);
      }
      await prefs.setString('notified_keys', jsonEncode(keys));
    } catch (_) {}
  }

  static Future<void> saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notif_enabled', enabled);
    await prefs.setBool('notif_sound', sound);
  }

  static Future<void> start() async {
    await loadSettings();
    await MuteStore.load();
    if (!_inited) {
      _inited = true;
      try {
        const settings = InitializationSettings(
            android: AndroidInitializationSettings('ic_stat_notify'));
        await _plugin.initialize(settings,
            onDidReceiveNotificationResponse: (resp) =>
                _handleTapPayload(resp.payload));
        // برنامه با کلیک روی اعلان باز شده (حالت سرد): همان گفتگو باز شود.
        try {
          final launch = await _plugin.getNotificationAppLaunchDetails();
          if (launch != null && launch.didNotificationLaunchApp) {
            _handleTapPayload(launch.notificationResponse?.payload);
          }
        } catch (_) {}
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        if (android != null) {
          await android.requestNotificationsPermission();
          await android.createNotificationChannel(      AndroidNotificationChannel(
            'chat',
            tr('پیام‌ها و اعلان‌ها'),
            description: tr('اعلان فوری پیام‌ها، اطلاعیه‌ها و چت‌های شخصی'),
            importance: Importance.high,
            playSound: true,
            enableVibration: true,
            showBadge: true,
          ));
          await android.createNotificationChannel(AndroidNotificationChannel(
            'calls_v2',
            tr('تماس‌های ورودی'),
            description: tr('اعلان تمام‌صفحه و زنگ بلند تماس‌های صوتی و تصویری ورودی'),
            importance: Importance.max,
            playSound: true,
            sound: const UriAndroidNotificationSound('content://settings/system/ringtone'),
            audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
            enableVibration: true,
            vibrationPattern: Int64List.fromList([0, 800, 1000, 800, 1000]),
            showBadge: true,
          ));
        }
      } catch (_) {}
      // با هر بازگشت برنامه به پس‌زمینه، بلافاصله پیام‌های جدید بررسی شود
      try {
        WidgetsBinding.instance.addObserver(_LifecycleWatcher());
      } catch (_) {}
      // وب: مجوز نمایش نوتیف مرورگر + اشتراک VAPID Web Push برای دریافت اعلان حتی با مرورگر بسته
      if (kIsWeb) {
        try {
          notif_platform.armPermissionOnFirstTap(Session.myId);
          notif_platform.saveSwConfig(Session.myId, kAppSecret);
          notif_platform.ensureWebPushSubscribed(Session.myId);
          // کلیک روی نوتیف مرورگر وقتی برنامه باز است: مستقیم همان گفتگو
          notif_platform.armOpenListener(
              (String c, String u) => handleOpenPayload(c, u));
        } catch (_) {}
      }
      // شنوندهٔ رویدادها باید قبل از اتصال وصل شود — وگرنه رویداد 'dms'
      // که سرور بلافاصله هنگام اتصال می‌فرستد افتاده و کشف چت‌های تازه انجام نمی‌شود
      try {
        _rtSub ??= WsChatTransport.instance.events.listen(_onRealtimeEvent);
      } catch (_) {}
      // اتصال لحظه‌ای از همان شروع برنامه
      try {
        final me = Session.myId;
        if (me.isNotEmpty) {
          await WsChatTransport.instance.ensureConnected(me);
        }
      } catch (_) {}
    }
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 12), (_) => pollOnce());
    Future.delayed(const Duration(seconds: 5), pollOnce);
  }

  /// رویدادهای لحظه‌ای سرور — همیشه فعال است (حتی وقتی صفحهٔ چت بسته است)
  static Future<void> _onRealtimeEvent(RealtimeEvent ev) async {
    try {
      if (ev.type == 'dms') {
        // لیست چت‌های شخصی از سرور: هر کانال ناشناس را کشف و اشتراک بزن
        final chans = (ev.data['channels'] as List?) ?? const [];
        var changed = false;
        for (final c in chans) {
          final ch = '$c';
          if (!ch.startsWith('dm_')) continue;
          final peer = _peerOfDm(ch);
          if (peer == null) continue;
          final dms = await DmStore.list();
          if (!dms.contains(peer)) {
            await DmStore.add(peer);
            changed = true;
          }
          // پایهٔ اعلان: اولین دیدن — پیام‌های اخیرِ نخوانده باید اعلان شوند
          if (!_lastNotified.containsKey(ch)) {
            _lastNotified[ch] = 0;
            changed = true;
          }
          WsChatTransport.instance.subscribe(ch);
        }
        if (changed) await _saveNotified();
        return;
      }
      if (ev.type == 'read_sync') {
        if (ev.channel.isNotEmpty) {
          await Unread.applyRemoteRead(ev.channel, ev.ts);
        }
        return;
      }
      if (ev.type == 'state') {
        // اتصال (یا اتصال مجدد) لحظه‌ای — همهٔ کانال‌ها و چت‌ها باید از همین
        // لحظه subscribe شوند تا پیام در هر صفحه‌ای از برنامه بیاید
        if (ev.data['connected'] == true) {
          await _ensureGlobalSubs();
          Unread.syncFromServer(force: true);
        }
        return;
      }
      if (ev.type == 'delete') {
        // حذف واقعی پیام: از کش محلی هم پاک شود حتی وقتی صفحهٔ چت بسته است
        final id = '${ev.data['id'] ?? ''}';
        if (id.isNotEmpty) {
          final key =
              ev.channel == 'local' ? 'local_notes' : 'chat_${ev.channel}';
          final msgs = await ChatService.loadLocal(key);
          await ChatService.saveLocal(
              key,
              msgs
                  .where((e) =>
                      '${e['k']}' != id && '${e['dl'] ?? 0}' != '1')
                  .toList());
          AppEvents.bump();
        }
        return;
      }
      if (ev.type == 'message') {
        final ch = ev.channel;
        // پیام مستقیم از کسی که هنوز در فهرست چت‌های من نیست
        if (ch.startsWith('dm_')) {
          final peer = _peerOfDm(ch);
          if (peer != null) {
            final dms = await DmStore.list();
            if (!dms.contains(peer)) {
              await DmStore.add(peer);
              if (!_lastNotified.containsKey(ch)) {
                _lastNotified[ch] = 0;
              }
              await _saveNotified();
              WsChatTransport.instance.subscribe(ch);
            }
          }
        }
        // ذخیره در کش محلی حتی وقتی صفحهٔ چت بسته است
        if (ch.isNotEmpty && ch != 'local') {
          try {
            await ChatService.mergeAndSaveLocal('chat_$ch', 'k', [ev.data]);
            AppEvents.bump();
          } catch (_) {}
        }
        // اعلان نزدیک‌به‌لحظه (با debounce تا پیام‌های پشت‌سرهم یکی شوند)
        _pollDebounce?.cancel();
        _pollDebounce =
            Timer(const Duration(milliseconds: 900), () => pollOnce());
      }
    } catch (_) {}
  }

  /// طرف مقابل چت شخصی dm_A_B را برمی‌گرداند (اگر من یکی از دو طرف باشم)
  static String? _peerOfDm(String ch) {
    final me = Session.myId;
    if (me.isEmpty) return null;
    final p = ch.split('_');
    if (p.length != 3) return null;
    if (p[1] == me && p[2] != me) return p[2];
    if (p[2] == me && p[1] != me) return p[1];
    return null;
  }

  /// اشتراک سراسری: عمومی + همهٔ کانال‌های عضو + همهٔ چت‌های شخصی.
  /// با هر اتصال (و مجدد) لحظه‌ای اجرا می‌شود تا پیام هر کانالی بدون
  /// بازکردن صفحهٔ آن کانال هم فوراً برسد.
  static Future<void> _ensureGlobalSubs() async {
    try {
      final me = Session.myId;
      if (me.isEmpty) return;
      WsChatTransport.instance.subscribe('public');
      WsChatTransport.instance.subscribe('announcements');
      for (final c in ChannelRegistry.channels) {
        if (!c.deleted && ChannelRegistry.isMember(c, me)) {
          WsChatTransport.instance.subscribe(c.id);
        }
      }
      for (final d in await DmStore.list()) {
        WsChatTransport.instance.subscribe(dmChannelId(me, d));
      }
    } catch (_) {}
  }

  static int _lastDmsPollMs = 0;
  static int _lastFullHttpPollMs = 0;

  static Future<void> pollOnce() async {
    try {
      final me = Session.myId;
      if (me.isEmpty) return;
      if (kIsWeb) {
        try {
          notif_platform.ensureWebPushSubscribed(me);
        } catch (_) {}
      }
      // حضور/آخرین بازدید قدیمی فقط وقتی WS قطع است (وقتی متصل است PresenceService خودش منتشر می‌کند)
      final wsUp = WsChatTransport.instance.isConnected;
      if (!wsUp) {
        try {
          await Presence.heartbeat();
        } catch (_) {}
      }
      // اتصال لحظه‌ای — اگر start قبل از ورود اجرا شده باشد یا قطع شده باشد
      try {
        if (!wsUp) {
          await WsChatTransport.instance.ensureConnected(me);
        }
      } catch (_) {}
      // اشتراک سراسری کانال‌ها و چت‌ها — پیام در هر صفحه‌ای برسد
      try {
        await _ensureGlobalSubs();
      } catch (_) {}
      // همگام‌سازی وضعیت خوانده‌شدن از سرور فقط وقتی WS قطع است (وقتی متصل است
      // read_sync از طریق WS می‌آید)؛ قبلاً هر ۱۲ ثانیه یک read-state اضافه بود
      if (!wsUp) {
        try {
          await Unread.syncFromServer();
        } catch (_) {}
      }
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      var changed = false;
      // کشف چت‌های شخصی تازه: وقتی WS متصل است op:'dms' آنی می‌رسد، پس فقط هر ۵ دقیقه پشتیبان؛
      // وقتی WS قطع است هر ۴۵ ثانیه بررسی می‌شود.
      final dmsIntervalMs = wsUp ? 300 * 1000 : 45 * 1000;
      if (nowMs - _lastDmsPollMs >= dmsIntervalMs) {
        _lastDmsPollMs = nowMs;
        try {
          final apiBase = ChatBackendConfig.resolvedApiBase();
          if (apiBase != null) {
            final resp = await Net.client.get(Uri.parse('$apiBase/dms?uid=${Uri.encodeComponent(me)}'), headers: Session.authHeaders())
                .timeout(const Duration(seconds: 10));
            if (resp.statusCode == 200) {
              final j = jsonDecode(resp.body) as Map<String, dynamic>;
              final list = (j['channels'] as List?) ?? const [];
              final known = await DmStore.list();
              var disc = false;
              for (final c in list) {
                final ch = '$c';
                final peer = _peerOfDm(ch);
                if (peer == null || known.contains(peer)) continue;
                await DmStore.add(peer);
                known.add(peer);
                // پایهٔ اعلان صفر → پیام‌های اخیرِ همین چت تازه اعلان شوند
                if (!_lastNotified.containsKey(ch)) _lastNotified[ch] = 0;
                WsChatTransport.instance.subscribe(ch);
                disc = true;
              }
              if (disc) changed = true;
            }
          }
        } catch (_) {}
      }
      // نوتیف‌ها: فقط وقتی فعال است — ولی اتصال/کشف/حضور همیشه انجام می‌شود
      if (!enabled) {
        if (changed) await _saveNotified();
        return;
      }
      // وقتی WebSocket متصل است، پیام‌ها لحظه‌ای می‌رسند — sweep کامل HTTP فقط هر ۵ دقیقه پشتیبان است.
      // وقتی WS قطع است کف ۶۰ ثانیه (نه هر ۱۲ ثانیهٔ تایمر) تا ترافیک پس‌زمینه منفجر نشود؛
      // قبلاً sweep دوازده‌ثانیه‌ای روی همهٔ کانال‌ها برای هر کاربر تا ~۱.۵GB در ماه می‌ساخت.
      final sweepIntervalMs = wsUp ? 300 * 1000 : 60 * 1000;
      if (nowMs - _lastFullHttpPollMs < sweepIntervalMs) {
        if (changed) await _saveNotified();
        return;
      }
      _lastFullHttpPollMs = nowMs;
      final chans = <String>['public', 'announcements'];
      for (final c in ChannelRegistry.channels) {
        if (!c.deleted && ChannelRegistry.isMember(c, me)) chans.add(c.id);
      }
      final dms = await DmStore.list();
      for (final d in dms) {
        chans.add(dmChannelId(me, d));
      }
      final prefs = await SharedPreferences.getInstance();
      if (!kIsWeb) {
        try {
          await prefs.setString('notif_bg_chans', jsonEncode(chans));
        } catch (_) {}
      }
      for (final ch in chans) {
        if (MuteStore.isMuted(ch)) continue;
        final msgs = await ChatService.poll(ch, sinceHours: 6);
        // ذخیره در کش محلی — پیام‌ها در هر صفحه‌ای از برنامه (حتی بیرون از
        // چت) بلافاصله دیده و نشان خوانده‌نشده به‌روز می‌شود
        if (msgs.isNotEmpty) {
          try {
            final before = await ChatService.loadLocal('chat_$ch');
            var newestLocal = 0;
            for (final m in before) {
              final bt = ((m['t'] ?? 0) as num).toInt();
              if (bt > newestLocal) newestLocal = bt;
            }
            await ChatService.mergeAndSaveLocal('chat_$ch', 'k', msgs);
            var hasNew = false;
            for (final m in msgs) {
              final mt = ((m['t'] ?? 0) as num).toInt();
              if (mt > newestLocal) {
                hasNew = true;
                break;
              }
            }
            if (hasNew) AppEvents.bump();
          } catch (_) {}
        }
        if (!_lastNotified.containsKey(ch)) {
          // اولین دیدنِ کانال: پایه = حالا → پیام‌های قدیمی هرگز اعلان نمی‌شوند
          _lastNotified[ch] = nowMs;
          changed = true;
          continue;
        }
        var floor = _lastNotified[ch]!;
        final readAt = prefs.getInt('read_$ch') ?? 0;
        if (readAt > floor) floor = readAt;
        var newest = floor;
        var channelDirty = false;
        var lastSender = '';
        for (final m in msgs) {
          // فقط پیام واقعی — رسید «خوانده شد»، حضور و... اعلان نمی‌شوند
          final ty = '${m['ty'] ?? ''}';
          if (ty.isNotEmpty && ty != 'msg') continue;
          final mk = '${m['k'] ?? ''}';
          if (mk.isNotEmpty && _notifiedKeys.contains(mk)) continue; // بدون هیچ نوتیف تکراری
          final t = ((m['t'] ?? 0) as num).toInt();
          if (t > newest) newest = t;
          if (t <= floor) continue;
          final sender = '${m['i'] ?? ''}';
          if (sender == me) continue;
          // پیام‌های هدف‌دار (مثلاً اطلاع تأیید مدیر) فقط به گیرنده نمایش داده شوند
          final to = '${m['to'] ?? ''}';
          if (to.isNotEmpty && to != me) continue;
          final body = '${m['x'] ?? ''}';
          final img = '${m['img'] ?? ''}';
          final aud = '${m['aud'] ?? ''}';
          final fil = '${m['fil'] ?? ''}';
          // بدون محتوا → بدون اعلان بی‌دلیل
          if (body.isEmpty && img.isEmpty && aud.isEmpty && fil.isEmpty) {
            continue;
          }
          if (activeChannel == ch) {
            if (mk.isNotEmpty && _notifiedKeys.add(mk)) changed = true;
            continue;
          }
          // پیام تازه زیر پیام‌های قبلیِ همان گفتگو در اعلان انباشته می‌شود
          // (به‌جای جایگزین‌شدن و گم‌شدن) و کلیک روی اعلان همان گفتگو را باز می‌کند.
          final preview = body.isNotEmpty
              ? body
              : (img.isNotEmpty
                  ? tr('تصویر فرستاد')
                  : (aud.isNotEmpty
                      ? tr('پیام صوتی فرستاد')
                      : tr('فایل فرستاد')));
          lastSender = '${m['n'] ?? ''}';
          _appendToInbox(ch, lastSender, preview, t);
          channelDirty = true;
          if (mk.isNotEmpty && _notifiedKeys.add(mk)) changed = true;
        }
        if (channelDirty) {
          await _showConversation(ch, _convTitleFor(ch, lastSender),
              peer: _peerOfDm(ch) ?? '');
        }
        if (newest != _lastNotified[ch]) {
          _lastNotified[ch] = newest;
          changed = true;
        }
      }
      if (changed) await _saveNotified();
    } catch (_) {}
  }

  static Future<void> _onResume() async {
    await Future.delayed(const Duration(milliseconds: 600));
    await pollOnce();
    // نشان‌ها و فهرست‌ها با بازگشت به برنامه تازه شوند
    AppEvents.bump();
  }

  static int _notifIdForChannel(String channel) =>
      channel.isEmpty ? 10001 : (10000 + (channel.hashCode & 0x3FFFFFFF));

  static String _convTitleFor(String ch, String lastSender) {
    if (ch.startsWith('dm_')) {
      return lastSender.isNotEmpty ? lastSender : tr('پیام خصوصی');
    }
    final def = ChannelRegistry.byId(ch);
    if (def != null && def.name.isNotEmpty) return def.name;
    if (ch == 'public') return tr('عمومی طایفه');
    if (ch == 'announcements') return tr('اطلاعیه‌ها');
    return lastSender.isNotEmpty ? lastSender : tr('پیام جدید');
  }

  /// اعلان پشته‌ای یک گفتگو: همهٔ پیام‌های تازه زیر هم (MessagingStyle)،
  /// با نام فرستنده و متن هر پیام؛ کلیک، دقیقاً همین گفتگو را باز می‌کند.
  static Future<void> _showConversation(String channel, String convTitle,
      {String peer = ''}) async {
    final msgs = (_inbox[channel] ?? const <Map<String, Object>>[]).toList();
    if (msgs.isEmpty) return;
    if (kIsWeb) {
      try {
        final last = msgs.last;
        final isDm = channel.startsWith('dm_');
        final bodyText = isDm || '${last['s'] ?? ''}'.isEmpty
            ? '${last['b'] ?? ''}'
            : '${last['s'] ?? ''}: ${last['b'] ?? ''}';
        await notif_platform.showWebNotification(convTitle, bodyText,
            channel: channel, peer: peer);
      } catch (_) {}
      return;
    }
    final isDm = channel.startsWith('dm_');
    final styleMessages = <Message>[];
    for (final mm in msgs) {
      final ts = (mm['t'] as num?)?.toInt() ?? 0;
      styleMessages.add(Message(
        '${mm['b'] ?? ''}',
        DateTime.fromMillisecondsSinceEpoch(ts > 0 ? ts : DateTime.now().millisecondsSinceEpoch),
        Person(name: '${mm['s'] ?? convTitle}'),
      ));
    }
    try {
      await _plugin.show(
        _notifIdForChannel(channel),
        convTitle,
        '${msgs.last['b'] ?? ''}',
        NotificationDetails(
          android: AndroidNotificationDetails(
            'chat',
            tr('پیام‌ها و اعلان‌ها'),
            icon: 'ic_stat_notify',
            largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
            color: const Color(0xFF145DA0),
            tag: 'bgb-$channel',
            groupKey: 'bgb_messages',
            setAsGroupSummary: false,
            styleInformation: MessagingStyleInformation(
              Person(name: tr('من')),
              messages: styleMessages,
              groupConversation: !isDm,
              conversationTitle: convTitle,
            ),
            importance: Importance.high,
            priority: Priority.high,
            playSound: sound,
            enableVibration: true,
            channelShowBadge: true,
          ),
        ),
        payload: payloadFor(channel, peer),
      );
    } catch (_) {}
  }

  static Future<void> _show(String title, String body,
      {String channel = ''}) async {
    // جلوگیری از رگبار نوتیف: حداکثر یک اعلان در هر ۲۵ ثانیه به‌ازای هر گفتگو
    // (اعلان‌های عمومی/هشدار همیشه رد می‌شوند — کول‌داون فقط برای گفتگوهاست
    // که مسیرشان _showConversation است؛ این مسیر فقط هشدارهای سیستمی است.)
    if (channel.isNotEmpty && channel != 'call' && channel != 'alert') {
      final now = DateTime.now().millisecondsSinceEpoch;
      final prev = _lastShownByChannel[channel] ?? 0;
      if (now - prev < _notifCooldownMs) return;
      _lastShownByChannel[channel] = now;
    }
    // وب: نوتیفیکشن مرورگر (PWA) — پلاگین محلی روی وب کار نمی‌کند
    if (kIsWeb) {
      try {
        await notif_platform.showWebNotification(title, body, channel: channel);
      } catch (_) {}
      return;
    }
    try {
      await _plugin.show(
        _notifIdForChannel(channel),
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails('chat', tr('پیام‌ها و اعلان‌ها'),
              icon: 'ic_stat_notify',
              largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
              color: const Color(0xFF145DA0),
              tag: channel.isNotEmpty ? 'bgb-$channel' : null,
              groupKey: 'bgb_messages',
              setAsGroupSummary: false,
              styleInformation: BigTextStyleInformation(body, contentTitle: title),
              onlyAlertOnce: channel != 'call',
              importance: Importance.high,
              priority: Priority.high,
              playSound: sound,
              enableVibration: true,
              channelShowBadge: true),
        ),
      );
    } catch (_) {}
  }

  static const int _incomingCallNotifId = 19999;

  /// اعلان عمومی (هشدار) بدون محدودیت کول‌داون چینل — برای هشدارهای
  /// سیستمی مانند ورود چند‌دستگاهی. در وب، notification مرورگر (PWA).
  static Future<void> showAlert(String title, String body) async {
    await _show(title, body, channel: 'alert');
  }

  static Future<void> showIncomingCallNotification({
    required String fromName,
    required bool video,
    required String room,
  }) async {
    if (kIsWeb) {
      await notif_platform.showWebNotification(
        video ? tr('تماس تصویری ورودی') : tr('تماس صوتی ورودی'),
        trf('{0} در حال تماس با شماست', [fromName]),
        channel: 'call',
      );
      return;
    }
    try {
      await _plugin.show(
        _incomingCallNotifId,
        video ? tr('تماس تصویری ورودی') : tr('تماس صوتی ورودی'),
        trf('{0} در حال تماس با شماست', [fromName]),
        NotificationDetails(
          android: AndroidNotificationDetails(
            'calls_v2',
            tr('تماس‌های ورودی'),
            icon: 'ic_stat_notify',
            largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
            color: const Color(0xFF145DA0),
            tag: 'bgb-call-$room',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.call,
            fullScreenIntent: true,
            ongoing: true,
            autoCancel: false,
            playSound: true,
            sound: const UriAndroidNotificationSound('content://settings/system/ringtone'),
            audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
            enableVibration: true,
            vibrationPattern: Int64List.fromList([0, 800, 1000, 800, 1000]),
            additionalFlags: Int32List.fromList([4]), // FLAG_INSISTENT: continuous ring
            timeoutAfter: 45000,
          ),
        ),
      );
    } catch (_) {}
  }

  static Future<void> cancelIncomingCallNotification() async {
    if (kIsWeb) return;
    try {
      await _plugin.cancel(_incomingCallNotifId);
    } catch (_) {}
  }
}

/// شناسه‌ی کانال چت شخصی دو نفر (یکتا و یکسان از دو طرف)
String dmChannelId(String a, String b) {
  final ids = [a, b]..sort();
  return 'dm_${ids[0]}_${ids[1]}';
}

/// با بازگشت برنامه از پس‌زمینه، بلافاصله پیام‌های جدید بررسی شوند
class _LifecycleWatcher extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      NotifService._onResume();
    }
  }
}

/// فهرست چت‌های شخصی من
class DmStore {
  static Future<List<String>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('my_dms') ?? '[]';
    try {
      return (jsonDecode(raw) as List).map((e) => '$e').toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> add(String pid) async {
    if (pid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final l = await list();
    l.remove(pid);
    l.insert(0, pid);
    await prefs.setString('my_dms', jsonEncode(l.take(50).toList()));
  }
}

/// خوانده‌نشده‌ها
class Unread {
  static Future<int> forChannel(String chanId) async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt('read_$chanId') ?? 0;
    final key = chanId == 'local' ? 'local_notes' : 'chat_$chanId';
    final items = await ChatService.loadLocal(key);
    var n = 0;
    for (final m in items) {
      if ('${m['dl'] ?? 0}' == '1') continue; // پیام حذف‌شده ناخوانده حساب نمی‌شود
      final t = ((m['t'] ?? 0) as num).toInt();
      if (t > last && '${m['i']}' != Session.myId) n++;
    }
    return n;
  }

  static int _lastSyncFromServerMs = 0;

  static Future<void> applyRemoteRead(String chanId, int remoteTs) async {
    if (chanId.isEmpty || chanId == 'local' || remoteTs <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    final local = prefs.getInt('read_$chanId') ?? 0;
    if (remoteTs <= local) return;
    await prefs.setInt('read_$chanId', remoteTs);
    if (remoteTs > (NotifService._lastNotified[chanId] ?? 0)) {
      NotifService._lastNotified[chanId] = remoteTs;
      await NotifService._saveNotified();
    }
    AppEvents.bump();
  }

  static Future<void> syncFromServer({bool force = false}) async {
    final me = Session.myId;
    if (me.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    // force (بعد از اتصال مجدد WS): حداقل ۶۰s فاصله؛ عادی (WS قطع): کف ۱۲۰s
    final floorMs = force ? 60 * 1000 : 120 * 1000;
    if (now - _lastSyncFromServerMs < floorMs) return;
    _lastSyncFromServerMs = now;
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase == null) return;
      final resp = await Net.client.get(
            Uri.parse('$apiBase/read-state?uid=${Uri.encodeComponent(me)}'),
            headers: Session.authHeaders(),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return;
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final cursors = (j['cursors'] as Map?) ?? const {};
      final prefs = await SharedPreferences.getInstance();
      var anyChanged = false;
      for (final entry in cursors.entries) {
        final ch = '${entry.key}';
        final val = entry.value;
        final rt = val is Map ? ((val['t'] ?? 0) as num).toInt() : 0;
        if (ch.isEmpty || rt <= 0) continue;
        final local = prefs.getInt('read_$ch') ?? 0;
        if (rt > local) {
          await prefs.setInt('read_$ch', rt);
          if (rt > (NotifService._lastNotified[ch] ?? 0)) {
            NotifService._lastNotified[ch] = rt;
          }
          anyChanged = true;
        }
      }
      if (anyChanged) {
        await NotifService._saveNotified();
        AppEvents.bump();
      }
    } catch (_) {}
  }

  static Future<void> markRead(String chanId) async {
    final prefs = await SharedPreferences.getInstance();
    var now = DateTime.now().millisecondsSinceEpoch;
    // ساعت دستگاه دیگر ممکن است جلوتر باشد؛ نشانگر را تا آخرین پیام
    // موجود در کانال بالا می‌بریم تا پیام دیده‌شده دوباره ناخوانده نماند.
    try {
      final key = chanId == 'local' ? 'local_notes' : 'chat_$chanId';
      final items = await ChatService.loadLocal(key);
      for (final m in items) {
        final t = ((m['t'] ?? 0) as num).toInt();
        if (t > now) now = t;
      }
    } catch (_) {}
    final prev = prefs.getInt('read_$chanId') ?? 0;
    final ts = now > prev ? now : prev;
    await prefs.setInt('read_$chanId', ts);
    // با باز شدن گفتگو، پایهٔ اطلاع‌رسانی هم بالا می‌رود تا پیام‌های
    // دیده‌شده دوباره اعلان نشوند
    if (ts > (NotifService._lastNotified[chanId] ?? 0)) {
      NotifService._lastNotified[chanId] = ts;
      await NotifService._saveNotified();
    }
    if (chanId != 'local' && Session.myId.isNotEmpty) {
      final me = Session.myId;
      if (WsChatTransport.instance.isConnected) {
        WsChatTransport.instance.sendRead(chanId, ts);
      }
      try {
        final apiBase = ChatBackendConfig.resolvedApiBase();
        if (apiBase != null) {
          Net.client.post(
                Uri.parse('$apiBase/read-state'),
                headers: Session.authHeaders(jsonContent: true),
                body: jsonEncode({'uid': me, 'ch': chanId, 't': ts}),
              )
              .timeout(const Duration(seconds: 6))
              .catchError((_) => http.Response('', 500));
        }
      } catch (_) {}
    }
  }

  static final ValueNotifier<int> totalCount = ValueNotifier<int>(0);
  static bool _totalRefreshing = false;

  static Future<void> refreshTotal() async {
    if (_totalRefreshing) return;
    _totalRefreshing = true;
    try {
      totalCount.value = await total();
    } catch (_) {
    } finally {
      _totalRefreshing = false;
    }
  }

  static Future<int> total() async {
    var n = 0;
    if (!MuteStore.ids.contains('public')) n += await forChannel('public');
    if (!MuteStore.ids.contains('announcements')) {
      n += await forChannel('announcements');
    }
    for (final c in ChannelRegistry.channels) {
      if (!c.deleted &&
          ChannelRegistry.isMember(c, Session.myId) &&
          !MuteStore.ids.contains(c.id)) {
        n += await forChannel(c.id);
      }
    }
    for (final d in await DmStore.list()) {
      final cid = dmChannelId(Session.myId, d);
      if (!MuteStore.ids.contains(cid)) n += await forChannel(cid);
    }
    return n;
  }
}


/// حضور/آخرین بازدید + رسید خوانده‌شدن + بلاک دستگاه
class Presence {
  static int lastPost = 0;

  static Future<void> heartbeat() async {
    final me = Session.myId;
    if (me.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - lastPost < 3 * 60 * 1000) return;
    lastPost = now;
    await ChatService.post('presence', {
      'ty': 'pres',
      // شناسه پایدار به‌ازای هر کاربر — ON CONFLICT همان ردیف را به‌روز می‌کند (بدون ردیف تکراری)
      'id': 'pres_$me',
      'pid': me,
      't': now,
    });
  }

  static Future<int> lastSeenOf(String pid) async {
    try {
      final list = await ChatService.syncLatest('presence', 'presence_cache', 'id');
      var best = 0;
      for (final m in list) {
        if ('${m['ty']}' == 'pres' && '${m['pid']}' == pid) {
          final t = ((m['t'] ?? 0) as num).toInt();
          if (t > best) best = t;
        }
      }
      return best;
    } catch (_) {
      return 0;
    }
  }

  static String fmt(int t) {
    if (t == 0) return tr('نامشخص');
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    final now = DateTime.now();
    final hm = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return trf('امروز {0}', [hm]);
    }
    return FundRegistry.faJalaliDateTime(d);
  }
}

/// رسید «خوانده شد» برای تیک آبی
class SeenReceipts {
  static Future<void> post(String chanId) async {
    final me = Session.myId;
    if (me.isEmpty || chanId == 'local') return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await ChatService.post(chanId, {
      'ty': 'seen',
      'id': 'seen_${me}_$chanId',
      'pid': me,
      't': now,
    }, noPush: true);
  }

  /// آخرین زمان خوانده‌شدن توسط دیگران در این گفتگو
  static Future<int> lastSeenByOther(
      String chanId, List<Map<String, dynamic>> items) async {
    final me = Session.myId;
    var seen = 0;
    var active = 0;
    for (final m in items) {
      final t = ((m['t'] ?? 0) as num).toInt();
      final who = '${m['i'] ?? m['pid'] ?? ''}';
      final ty = '${m['ty'] ?? ''}';
      if (who == me) continue;
      if (ty == 'seen' && t > seen) seen = t;
      if (ty != 'seen' && t > active) active = t;
    }
    return seen > 0 ? seen : -active;
  }
}

/// لیست سیاه دستگاه‌ها (غیرقابل ورود با هر حساب)
class Blocklist {
  static Set<String> devices = {};
  static Future<void>? _refreshInFlight;

  static void _apply(List<Map<String, dynamic>> list) {
    final blocked = <String>{};
    for (final m in list) {
      // 'rm' -> entferne einen spezifischen Schlüssel; 'dv' -> füge hinzu
      final rm = '${m['rm'] ?? ''}';
      final dv = '${m['dv'] ?? ''}';
      if (rm.isNotEmpty) blocked.remove(rm);
      if (dv.isNotEmpty) blocked.add(dv);
    }
    devices = blocked;
  }

  static Future<void> _refreshLatest() async {
    try {
      final list =
          await ChatService.syncLatest('blocklist', 'blocklist_cache', 'id');
      _apply(list);
    } catch (_) {}
  }

  static Future<void> load() async {
    // Use the last-known list immediately; a slow ntfy request must not hold
    // the invite gate open indefinitely or discard cached block decisions.
    try {
      _apply(await ChatService.loadLocal('blocklist_cache'));
    } catch (_) {}

    final inFlight = _refreshInFlight;
    late final Future<void> refresh;
    if (inFlight != null) {
      refresh = inFlight;
    } else {
      refresh = _refreshLatest();
      _refreshInFlight = refresh;
      unawaited(refresh.then<void>((_) {
        if (identical(_refreshInFlight, refresh)) _refreshInFlight = null;
      }, onError: (Object _) {
        if (identical(_refreshInFlight, refresh)) _refreshInFlight = null;
      }));
    }

    // The remote refresh still applies to the cache/device set when it
    // finishes, but login checks need only wait briefly for a fresh result.
    try {
      await refresh.timeout(const Duration(seconds: 5), onTimeout: () {});
    } catch (_) {}
  }

  static bool isBlocked(String device) => devices.contains(device);

  static Future<void> _serverSync(String action, String key) async {
    try {
      final api = ChatBackendConfig.resolvedApiBase();
      if (api == null || key.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      final tok = (prefs.getString('admin_email_token') ?? '').trim();
      await Net.client
          .post(Uri.parse('$api/admin/devices/$action'),
              headers: {
                ...Session.authHeaders(jsonContent: true),
                if (tok.isNotEmpty) 'x-admin-token': tok,
              },
              body: jsonEncode({
                'device_key': key,
                if (tok.isNotEmpty) 'token': tok,
              }))
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  /// مسدودسازی دستگاه؛ اگر شناسهٔ پایدار (du) داده شود فقط همان
  /// دستگاه مسدود می‌شود (نه همهٔ گوشی‌های هم‌مدل)
  static Future<void> block(String device, String by, {String du = ''}) async {
    final key = du.isNotEmpty ? du : device;
    if (key.isEmpty) return;
    devices.add(key);
    await ChatService.post('blocklist', {
      'ty': 'blk',
      'id': 'blk_${key.hashCode}',
      'dv': key,
      'by': by,
      't': DateTime.now().millisecondsSinceEpoch,
    });
    await _serverSync('block', key);
  }

  static Future<void> unblock(String device) async {
    devices.remove(device);
    await ChatService.post('blocklist', {
      'ty': 'blk',
      'id': 'blk_${device.hashCode}',
      'dv': '',
      'rm': device,
      'by': Session.myId,
      't': DateTime.now().millisecondsSinceEpoch,
    });
    await _serverSync('unblock', device);
    await load();
  }
}
