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
      final tag = '${data['tag'] ?? 'bgb-msg'}';
      await plugin.show(
        tag.hashCode & 0x7fffffff,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'chat',
            tr('پیام‌ها و اعلان‌ها'),
            icon: 'ic_stat_notify',
            color: const Color(0xFF145DA0),
            tag: tag,
            importance: Importance.high,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
          ),
        ),
      );
    }
  } catch (_) {}
}

class FcmService {
  static bool _inited = false;
  static String? _token;
  static StreamSubscription<String>? _refreshSub;
  static StreamSubscription<RemoteMessage>? _fgSub;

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
