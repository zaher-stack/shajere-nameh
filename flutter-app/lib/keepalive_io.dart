import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

bool get _android => Platform.isAndroid;

Future<void> initKeepAlive() async {
  if (!_android) return;
  try {
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'chat_keepalive',
        channelName: 'اتصال پیام‌ها',
        channelDescription: 'دریافت فوری پیام‌ها و اعلان‌ها',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  } catch (_) {}
}

Future<void> startKeepAlive() async {
  if (!_android) return;
  try {
    final r = await FlutterForegroundTask.startService(
      notificationTitle: 'بگ‌زاده‌های بانه',
      notificationText: 'دریافت فوری پیام‌ها فعال است',
    );
    // اگر سرویس از قبل فعال است یا مجوز ندارد، بی‌صدا رد می‌شویم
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
