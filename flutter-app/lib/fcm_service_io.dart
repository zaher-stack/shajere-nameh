import 'dart:async';
import 'i18n.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'net_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat_transport.dart';
import 'notif.dart';
import 'session.dart';

/// دریافت اعلان FCM حتی وقتی برنامه کاملاً بسته یا kill شده است
@pragma('vm:entry-point')
Future<void> _firebaseBgHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
    // اگر پیام دارای notification payload باشد، سیستم اندروید خودش اعلان را نشان می‌دهد
    if (message.notification != null) return;
    final data = message.data;
    final type = '${data['type'] ?? 'msg'}';
    final title = '${data['title'] ?? 'بگ‌زاده‌های بانه'}';
    final body = '${data['body'] ?? (type == 'call' ? 'تماس ورودی' : 'پیام جدید دارید')}';
    final plugin = FlutterLocalNotificationsPlugin();
    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_notify'),
    );
    await plugin.initialize(initSettings);
    if (type == 'call') {
      final room = '${data['room'] ?? ''}';
      await plugin.show(
        19999,
        title,
        body,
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
            timeoutAfter: 45000,
          ),
        ),
      );
    } else {
      final ch = '${data['ch'] ?? ''}';
      final sender = '${data['senderName'] ?? ''}';
      final isDm = ch.startsWith('dm_');
      final convTitle = isDm && sender.isNotEmpty ? sender : title;
      // انباشته‌کردن روی پیام‌های قبلی همین گفتگو (همان ذخیره‌ای که فرانت هم می‌خواند)
      var inboxEntries = <Map<String, Object>>[];
      String myId = '';
      try {
        final prefs = await SharedPreferences.getInstance();
        myId = prefs.getString('my_id') ?? '';
        final raw = prefs.getString('notif_inbox_v1') ?? '{}';
        final all = jsonDecode(raw) as Map<String, dynamic>;
        final cur = (all[ch] as List?) ?? const [];
        inboxEntries = cur
            .whereType<Map>()
            .map((e) => <String, Object>{
                  's': '${e['s'] ?? ''}',
                  'b': '${e['b'] ?? ''}',
                  't': (e['t'] as num?)?.toInt() ?? 0,
                })
            .toList();
        final ts = int.tryParse('${data['msgMs'] ?? ''}') ??
            DateTime.now().millisecondsSinceEpoch;
        inboxEntries.add(<String, Object>{
          's': sender.isNotEmpty ? sender : convTitle,
          'b': body,
          't': ts,
        });
        while (inboxEntries.length > 12) {
          inboxEntries.removeAt(0);
        }
        all[ch] = inboxEntries;
        await prefs.setString('notif_inbox_v1', jsonEncode(all));
      } catch (_) {}
      String peer = '';
      if (isDm && myId.isNotEmpty) {
        final parts = ch.split('_');
        if (parts.length == 3) {
          peer = parts[1] == myId ? parts[2] : (parts[2] == myId ? parts[1] : '');
        }
      }
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final styleMessages = inboxEntries
          .map((mm) => Message(
                '${mm['b'] ?? ''}',
                DateTime.fromMillisecondsSinceEpoch(
                    ((mm['t'] as num?)?.toInt() ?? 0) > 0
                        ? (mm['t'] as num).toInt()
                        : nowMs),
                Person(name: '${mm['s'] ?? convTitle}'),
              ))
          .toList();
      await plugin.show(
        ch.isEmpty ? 10001 : (10000 + (ch.hashCode & 0x3FFFFFFF)),
        convTitle,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'chat',
            tr('پیام‌ها و اعلان‌ها'),
            icon: 'ic_stat_notify',
            largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
            color: const Color(0xFF145DA0),
            tag: ch.isNotEmpty ? 'bgb-$ch' : 'bgb-msg',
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
            playSound: true,
            enableVibration: true,
          ),
        ),
        payload: Uri(scheme: 'bgbopen', host: 'chat', queryParameters: {
          'c': ch,
          if (peer.isNotEmpty) 'u': peer,
        }).toString(),
      );
    }
  } catch (_) {}
}

class FcmService {
  static bool _inited = false;
  static String? _token;
  static StreamSubscription<String>? _refreshSub;
  static StreamSubscription<RemoteMessage>? _fgSub;
  static StreamSubscription<RemoteMessage>? _openedSub;

  static String? get currentToken => _token;
  static Future<void> refreshLang() async {
    final t = _token;
    if (t != null && t.isNotEmpty) await _registerWithServer(t);
  }

  static Future<String> _deviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('fcm_device_id') ?? '';
    if (id.isEmpty) {
      final rng = Random.secure();
      final bytes = List<int>.generate(8, (_) => rng.nextInt(256));
      id = 'and_${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
      await prefs.setString('fcm_device_id', id);
    }
    return id;
  }

  /// مسیریابی کلیک روی اعلان FCM به payload استاندارد کلیک اعلان محلی
  /// (همان فرمت bgbopen که هندلر پس‌زمینه در اعلان محلی می‌گذارد).
  static void _routeOpenedMessage(RemoteMessage msg) {
    final data = msg.data;
    if ('${data['type'] ?? ''}' == 'call') return;
    final ch = '${data['ch'] ?? ''}'.trim();
    if (ch.isEmpty) return;
    var peer = '';
    if (ch.startsWith('dm_')) {
      final parts = ch.split('_');
      if (parts.length == 3) {
        peer = parts[1] == Session.myId
            ? parts[2]
            : (parts[2] == Session.myId ? parts[1] : '');
      }
    }
    NotifService.queuePayload(NotifService.payloadFor(ch, peer));
  }

  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    if (_inited) {
      await syncToken();
      return;
    }
    _inited = true;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_firebaseBgHandler);
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      _refreshSub ??= fm.onTokenRefresh.listen((t) {
        _token = t;
        unawaited(_registerWithServer(t));
      });
      _fgSub ??= FirebaseMessaging.onMessage.listen((msg) {
        final data = msg.data;
        if ('${data['type'] ?? ''}' == 'call') {
          unawaited(NotifService.showIncomingCallNotification(
            fromName: '${data['peerName'] ?? 'یکی از اعضا'}',
            video: '${data['video'] ?? '0'}' == '1',
            room: '${data['room'] ?? ''}',
          ));
        }
      });
      // کلیک روی اعلان نمایشی FCM: برنامه در پس‌زمینه بوده (onMessageOpenedApp)
      // یا کاملاً کشته شده و از اعلان باز شده (getInitialMessage) — در هر دو
      // حالت دقیقاً همان گفتگو باز شود، نه فقط صفحهٔ خانه.
      _openedSub ??=
          FirebaseMessaging.onMessageOpenedApp.listen(_routeOpenedMessage);
      try {
        final initial = await fm.getInitialMessage();
        if (initial != null) _routeOpenedMessage(initial);
      } catch (_) {}
      await syncToken();
    } catch (e) {
      debugPrint('[FCM] init skipped: $e');
    }
  }

  static Future<void> syncToken() async {
    if (!Platform.isAndroid) return;
    try {
      if (!_inited) {
        await init();
        return;
      }
      final t = await FirebaseMessaging.instance.getToken();
      if (t != null && t.isNotEmpty) {
        _token = t;
        await _registerWithServer(t);
      }
    } catch (e) {
      debugPrint('[FCM] getToken skipped: $e');
    }
  }

  static Future<void> _registerWithServer(String token) async {
    try {
      await ChatBackendConfig.load();
      final uid = Session.myId.trim();
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (uid.isEmpty || token.isEmpty || apiBase == null) return;
      final deviceId = await _deviceId();
      final resp = await Net.client.post(
            Uri.parse('$apiBase/push/register'),
            headers: Session.authHeaders(jsonContent: true),
            body: jsonEncode({
              'uid': uid,
              'device_id': deviceId,
              'token': token,
              'lang': currentLang.name,
            }),
          )
          .timeout(const Duration(seconds: 10));
      debugPrint('[FCM] register status=${resp.statusCode}');
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('fcm_registered', true);
      }
    } catch (e) {
      debugPrint('[FCM] register err: $e');
    }
  }

  static Future<void> unregister() async {
    if (!Platform.isAndroid) return;
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      final uid = Session.myId.trim();
      final deviceId = await _deviceId();
      if (apiBase != null && (uid.isNotEmpty || (_token?.isNotEmpty ?? false))) {
        await Net.client.post(
              Uri.parse('$apiBase/push/unregister'),
              headers: Session.authHeaders(jsonContent: true),
              body: jsonEncode({
                'uid': uid,
                'device_id': deviceId,
                if (_token != null) 'token': _token,
              }),
            )
            .timeout(const Duration(seconds: 8));
      }
    } catch (_) {}
  }
}
