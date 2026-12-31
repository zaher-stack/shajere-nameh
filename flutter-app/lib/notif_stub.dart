/// پیاده‌سازی پیش‌فرض نوتیف وب — روی اندروید/آی‌اواس استفاده نمی‌شود
/// (flutter_local_notifications خودش کار می‌کند).
Future<void> showWebNotification(String title, String body,
    {String channel = '', String peer = ''}) async {}

Future<void> requestWebPermission([String uid = '']) async {}

void armPermissionOnFirstTap([String uid = '']) {}

void armOpenListener(void Function(String channel, String peer) onOpen) {}

Future<void> ensureWebPushSubscribed(String uid) async {}

void saveSwConfig(String uid, String secret) {}
