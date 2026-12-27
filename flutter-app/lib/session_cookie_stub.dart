/// نسخهٔ نیتیو/استاب: کوکی و StorageManager فقط روی وب (به‌خصوص آیفون) معنا دارند.

Future<String?> readSessionCookieRaw() async => null;

Future<void> writeSessionCookieRaw(String value) async {}

Future<void> clearSessionCookieRaw() async {}

Future<bool> requestPersistentStorage() async => false;
