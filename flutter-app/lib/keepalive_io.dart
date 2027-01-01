import 'dart:convert';
import 'i18n.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'crypto.dart';

// isolate پس‌زمینه کلاینت مشترک isolate اصلی (Net) را ندارد؛ کلاینت محلی خودش:
final http.Client _bgClient = http.Client();

bool get _android => Platform.isAndroid;

@pragma('vm:entry-point')
void startBgNotifCallback() {
  FlutterForegroundTask.setTaskHandler(_BgNotifTaskHandler());
}

/// سرویس پس‌زمینهٔ واقعی اندروید:
/// حتی وقتی کاربر برنامه را می‌بندد یا صفحه قفل است، هر ۱۵ ثانیه
/// پیام‌های جدید (عمومی، اعلان‌ها، کانال‌ها و چت‌های شخصی) را دریافت کرده
/// و اعلان صوتی/لرزشی واقعی روی گوشی نمایش می‌دهد (بدون نیاز به Google Play / FCM).
class _BgNotifTaskHandler extends TaskHandler {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _inited = false;
  int _tick = 0;

  Future<void> _ensureNotifInit() async {
    if (_inited) return;
    _inited = true;
    try {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_notify'),
      );
      await _plugin.initialize(settings);
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(      AndroidNotificationChannel(
        'chat',
        tr('پیام‌ها و اعلان‌ها'),
        description: tr('اعلان فوری پیام‌ها، اطلاعیه‌ها و چت‌های شخصی'),
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ));
    } catch (_) {}
  }

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    await _ensureNotifInit();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    _checkNewMessages();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  Future<void> _checkNewMessages() async {
    try {
      _tick++;
      await _ensureNotifInit();
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      // وقتی برنامه باز است (foreground)، WebSocket فعال است و نباید یک Isolate دیگر
      // هر چند ثانیه HTTP و رمزگشایی AES-GCM اجرا کند (علت لگ و گرمی گوشی)
      if (prefs.getBool('app_in_foreground') ?? false) return;
      // اگر FCM فعال است، فقط به‌عنوان پشتیبان سبک هر ~۶ دقیقه یک‌بار بررسی شود
      if ((prefs.getBool('fcm_registered') ?? false) && _tick % 3 != 1) return;
      final enabled = prefs.getBool('notif_enabled') ?? true;
      if (!enabled) return;
      final sound = prefs.getBool('notif_sound') ?? true;
      final me = (prefs.getString('my_id') ?? '').trim();
      if (me.isEmpty) return;
      // میزبان برندهٔ پروب (isolate اصلی در api_host_chosen_v1 می‌نویسد؛
      // prefs.reload() ابتدای همین تابع آن را تازه می‌کند) — روی شبکه‌ای که
      // دامنه فیلتر است پس‌زمینه باید روی IP/آینه کار کند نه دامنهٔ ثابت.
      // این فهرست باید با ChatBackendConfig.candidateHosts هم‌گام بماند.
      final chosenHost = (prefs.getString('api_host_chosen_v1') ?? '').trim();
      const candidateHosts = [
        '85.133.145.228',
        'shajare.payeshschool.ir',
        'bagzadeh.payeshschool.ir'
      ];
      final host =
          candidateHosts.contains(chosenHost) ? chosenHost : candidateHosts.first;
      final apiBase = (prefs.getString('chat_api_url') ?? '').trim().isNotEmpty
          ? (prefs.getString('chat_api_url') ?? '').trim().replaceAll(RegExp(r'/+$'), '')
          : 'https://$host/api';

      Set<String> muted = {};
      try {
        muted = Set<String>.from(
            (jsonDecode(prefs.getString('muted') ?? '[]') as List)
                .map((e) => '$e'));
      } catch (_) {}

      final lastNotified = <String, int>{};
      try {
        final m = jsonDecode(prefs.getString('notified_map') ?? '{}')
            as Map<String, dynamic>;
        m.forEach((k, v) {
          if (v is num) lastNotified[k] = v.toInt();
        });
      } catch (_) {}

      final notifiedKeys = <String>{};
      try {
        notifiedKeys.addAll(
            (jsonDecode(prefs.getString('notified_keys') ?? '[]') as List)
                .map((e) => '$e'));
      } catch (_) {}

      final myDms = <String>{};
      try {
        myDms.addAll(
            (jsonDecode(prefs.getString('my_dms') ?? '[]') as List)
                .map((e) => '$e'));
      } catch (_) {}

      final chans = <String>{'public', 'announcements', 'darineh'};
      try {
        final saved = jsonDecode(prefs.getString('notif_bg_chans') ?? '[]') as List;
        for (final c in saved) {
          final id = '$c'.trim();
          if (id.isNotEmpty) chans.add(id);
        }
      } catch (_) {}
      for (final d in myDms) {
        if (d.isEmpty) continue;
        final pair = [me, d]..sort();
        chans.add('dm_${pair[0]}_${pair[1]}');
      }

      final authTok = (prefs.getString('user_session_token') ?? '').trim();
      final authHdrs = <String, String>{
        'X-User-Id': me,
        if (authTok.isNotEmpty) 'X-Session-Token': authTok,
      };

      // هر ~۴۵ ثانیه (هر ۳ تیک) کشف چت‌های شخصی تازه از سرور
      if (_tick % 3 == 1) {
        try {
          final resp = await _bgClient.get(Uri.parse('$apiBase/dms?uid=${Uri.encodeComponent(me)}'), headers: authHdrs)
              .timeout(const Duration(seconds: 8));
          if (resp.statusCode == 200) {
            final j = jsonDecode(resp.body) as Map<String, dynamic>;
            for (final c in (j['channels'] as List?) ?? const []) {
              final ch = '$c';
              if (ch.startsWith('dm_')) chans.add(ch);
            }
          }
        } catch (_) {}
      }

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final sinceMs = nowMs - const Duration(hours: 2).inMilliseconds;
      var changed = false;
      final serverRead = <String, int>{};
      try {
        final rs = await _bgClient.get(Uri.parse('$apiBase/read-state?uid=${Uri.encodeComponent(me)}'),
                headers: authHdrs)
            .timeout(const Duration(seconds: 6));
        if (rs.statusCode == 200) {
          final rj = jsonDecode(rs.body) as Map<String, dynamic>;
          final cur = (rj['cursors'] as Map?) ?? const {};
          cur.forEach((k, v) {
            if (v is Map) serverRead['$k'] = ((v['t'] ?? 0) as num).toInt();
          });
        }
      } catch (_) {}

      for (final ch in chans) {
        if (muted.contains(ch)) continue;
        try {
          final resp = await _bgClient.get(
                Uri.parse(
                    '$apiBase/channels/${Uri.encodeComponent(ch)}/messages?since=$sinceMs&limit=40'),
                headers: {'X-User-Id': me},
              )
              .timeout(const Duration(seconds: 8));
          if (resp.statusCode != 200) continue;
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          final rows = (j['messages'] as List?) ?? const [];

          if (!lastNotified.containsKey(ch)) {
            lastNotified[ch] = nowMs;
            changed = true;
            continue;
          }
          var floor = lastNotified[ch]!;
          final localRead = prefs.getInt('read_$ch') ?? 0;
          final remoteRead = serverRead[ch] ?? 0;
          final readAt = remoteRead > localRead ? remoteRead : localRead;
          if (remoteRead > localRead) await prefs.setInt('read_$ch', remoteRead);
          if (readAt > floor) floor = readAt;
          var newest = floor;

          for (final row in rows) {
            if (row is! Map) continue;
            final enc = '${row['body'] ?? ''}';
            if (!enc.startsWith('BGB1:')) continue;
            final clear = await decryptBundle(
                Uint8List.fromList(base64Decode(enc.substring(5))), kAppSecret);
            if (clear == null) continue;
            final m = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
            if ('${m['dl'] ?? 0}' == '1') continue;
            final ty = '${m['ty'] ?? ''}';
            if (ty.isNotEmpty && ty != 'msg') continue;
            final mk = '${m['k'] ?? ''}';
            if (mk.isNotEmpty && notifiedKeys.contains(mk)) continue;
            final t = ((m['t'] ?? 0) as num).toInt();
            if (t > newest) newest = t;
            if (t <= floor) continue;
            final sender = '${m['i'] ?? ''}';
            if (sender == me) continue;
            final to = '${m['to'] ?? ''}';
            if (to.isNotEmpty && to != me) continue;
            final text = '${m['x'] ?? ''}';
            final img = '${m['img'] ?? ''}';
            final aud = '${m['aud'] ?? ''}';
            if (text.isEmpty && img.isEmpty && aud.isEmpty) continue;
            final title = ch == 'announcements'
                ? trf('اطلاعیه جدید — {0}', [m['n'] ?? tr('مدیریت')])
                : '${m['n'] ?? 'پیام جدید'}';
            final body = text.isNotEmpty
                ? text
                : (img.isNotEmpty ? tr('تصویر فرستاد') : tr('پیام صوتی فرستاد'));
            final lastShownCh = prefs.getInt('bg_shown_$ch') ?? 0;
            if (nowMs - lastShownCh >= 25 * 1000) {
              await prefs.setInt('bg_shown_$ch', nowMs);
              await _plugin.show(
                10000 + (ch.hashCode & 0x3FFFFFFF),
                title,
                body,
                NotificationDetails(
                  android: AndroidNotificationDetails(
                    'chat',
                    tr('پیام‌ها و اعلان‌ها'),
                    icon: 'ic_stat_notify',
                    largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
                    color: const Color(0xFF145DA0),
                    tag: 'bgb-$ch',
                    groupKey: 'bgb_messages',
                    setAsGroupSummary: false,
                    styleInformation: BigTextStyleInformation(body, contentTitle: title),
                    onlyAlertOnce: true,
                    importance: Importance.high,
                    priority: Priority.high,
                    playSound: sound,
                    enableVibration: true,
                  ),
                ),
              );
            }
            if (mk.isNotEmpty && notifiedKeys.add(mk)) changed = true;
          }
          if (newest != lastNotified[ch]) {
            lastNotified[ch] = newest;
            changed = true;
          }
        } catch (_) {}
      }

      if (changed) {
        await prefs.setString('notified_map', jsonEncode(lastNotified));
        var keys = notifiedKeys.toList();
        if (keys.length > 800) keys = keys.sublist(keys.length - 800);
        await prefs.setString('notified_keys', jsonEncode(keys));
      }
    } catch (_) {}
  }
}

Future<void> initKeepAlive() async {
  if (!_android) return;
  try {
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'chat_keepalive',
        channelName: tr('اتصال پیام‌ها'),
        channelDescription: tr('دریافت فوری پیام‌ها و اعلان‌ها حتی هنگام بسته‌بودن برنامه'),
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(120000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: false,
        allowWifiLock: false,
      ),
    );
  } catch (_) {}
}

Future<void> startKeepAlive() async {
  if (!_android) return;
  try {
    final perm = await FlutterForegroundTask.checkNotificationPermission();
    if (perm != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    const iconSpec = NotificationIcon(
      metaDataName: 'com.pravera.flutter_foreground_task.notification_icon',
      backgroundColor: Color(0xFF145DA0),
    );
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(
        notificationTitle: tr('بگ‌زاده‌های بانه'),
        notificationText: tr('دریافت فوری پیام‌ها و اعلان‌ها فعال است'),
        notificationIcon: iconSpec,
        callback: startBgNotifCallback,
      );
      return;
    }
    final r = await FlutterForegroundTask.startService(
      notificationTitle: tr('بگ‌زاده‌های بانه'),
      notificationText: tr('دریافت فوری پیام‌ها و اعلان‌ها فعال است'),
      notificationIcon: iconSpec,
      callback: startBgNotifCallback,
    );
    if (r is ServiceRequestFailure) return;
  } catch (_) {}
}

Widget wrapKeepAlive(Widget child) {
  if (!_android) return child;
  try {
    return WithForegroundTask(child: child);
  } catch (_) {
    return child;
  }
}
