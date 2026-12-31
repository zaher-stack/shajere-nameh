import 'package:flutter/foundation.dart';
import 'i18n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'data.dart';
import 'jalali.dart';
import 'notif_stub.dart'
    if (dart.library.js_interop) 'notif_web.dart' as notif_platform;

class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _inited = false;

  static Future<void> init() async {
    if (kIsWeb) return;
    if (_inited) return;
    _inited = true;
    tzdata.initializeTimeZones();
    const settings = InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_notify'));
    await _plugin.initialize(settings);
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      await android.requestNotificationsPermission();
      await android.createNotificationChannel(      AndroidNotificationChannel(
        'alerts',
        tr('اعلان‌های برنامه'),
        description: tr('اعلان‌های صندوق، اطلاعیه و بخش‌های مختلف برنامه'),
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      ));
      await android.createNotificationChannel(      AndroidNotificationChannel(
        'reminders',
        tr('یادآوری‌های رویدادها'),
        description: tr('یادآوری رویدادها و گردهمایی‌های طایفه'),
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      ));
    }
  }

  static DateTime? parseWhen(String s) {
    var t = s;
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < fa.length; i++) {
      t = t.replaceAll(fa[i], '$i');
    }
    t = t.replaceAll('-', '/');
    final m = RegExp(r'(\d{4})/(\d{1,2})/(\d{1,2})').firstMatch(t);
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    if (y < 1700) {
      if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
      final g = Jalali(y, mo, d).toGregorian();
      return DateTime(g[0], g[1], g[2]);
    }
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return DateTime(y, mo, d);
  }

  static int? daysUntil(String whenText) {
    final dt = parseWhen(whenText);
    if (dt == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return dt.difference(today).inDays;
  }

  static Future<void> notifyNow(
      {required int id, required String title, required String body}) async {
    if (kIsWeb) {
      await notif_platform.showWebNotification(title, body);
      return;
    }
    await init();
    await _plugin.show(
      id,
      title,
      body,
            NotificationDetails(
        android: AndroidNotificationDetails('alerts', tr('اعلان‌های برنامه'),
            icon: 'ic_stat_notify',
            largeIcon: DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
            color: Color(0xFF145DA0),
            importance: Importance.high,
            priority: Priority.high,
            playSound: true,
            enableVibration: true),
      ),
    );
  }

  static Future<void> at(
      {required int id,
      required String title,
      required String body,
      required DateTime when}) async {
    if (kIsWeb) return;
    await init();
    final tehran = tz.getLocation('Asia/Tehran');
    await _zoned(id, title, body, when, tehran);
  }

  static Future<void> scheduleList(List<Map<String, dynamic>> events) async {
    if (kIsWeb) return;
    await init();
    await _plugin.cancelAll();
    final now = DateTime.now();
    final tehran = tz.getLocation('Asia/Tehran');
    var id = 1000;
    for (final e in events) {
      final when = parseWhen('${e['wh'] ?? e['date'] ?? ''}');
      if (when == null) continue;
      final title = '${e['ti'] ?? e['title'] ?? 'رویداد'}';
      final dayBefore = DateTime(when.year, when.month, when.day - 1, 9);
      if (dayBefore.isAfter(now)) {
        await _zoned(id++, tr('یادآوری رویداد'), trf('فردا: {0}', [title]), dayBefore, tehran);
      }
      final sameDay = DateTime(when.year, when.month, when.day, 8);
      if (sameDay.isAfter(now)) {
        await _zoned(id++, tr('رویداد امروز'), title, sameDay, tehran);
      }
    }
  }

  static Future<void> _zoned(int id, String title, String body, DateTime dt,
      tz.Location loc) async {
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(dt, loc),
            NotificationDetails(
        android: AndroidNotificationDetails('reminders', tr('یادآوری‌های رویدادها'),
            icon: 'ic_stat_notify',
            largeIcon: DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
            color: Color(0xFF145DA0),
            importance: Importance.high,
            priority: Priority.high),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }
}
