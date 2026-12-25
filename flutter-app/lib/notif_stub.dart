/// پیاده‌سازی پیش‌فرض نوتیف وب — روی اندروید/آی‌اواس استفاده نمی‌شود
/// (flutter_local_notifications خودش کار می‌کند).
Future<void> showWebNotification(String title, String body, {String channel = ''}) async {}

Future<void> requestWebPermission([String uid = '']) async {}

void armPermissionOnFirstTap([String uid = '']) {}

Future<void> ensureWebPushSubscribed(String uid) async {}

void saveSwConfig(String uid, String secret) {}
