/// ماندگاری نشست روی وب/آیفون — لایه‌های کوکی و ذخیرهٔ پایدار.
///
/// روی iOS/Safari سه اتفاق نشست را می‌تواند پاک کند: (۱) اپ نصب‌شده روی
/// صفحهٔ اصلی (PWA) حافظه‌اش (localStorage/IndexedDB) کاملاً از تب سافاری
/// جداست و هنگام نصب فقط کوکی‌ها کپی می‌شوند؛ (۲) در تب سافاری، ITP بعد از
/// هفت روز بدون تعامل همهٔ ذخیرهٔ اسکریپتی را پاک می‌کند؛ (۳) هنگام فشار
/// حافظه/generic eviction کل origin پاک می‌شود مگر اینکه مرورگر حالت
/// «پایدار» (persistent) داده باشد. کوکی این سه پاک‌سازی را رد می‌کند و
/// `navigator.storage.persist()` در PWA نصب‌شده معمولاً اعطا می‌شود — این
/// فایل هر دو لایه را فراهم می‌کند. (قرارداد: chat-server/CONNECTION-FREEZE.md)
import 'session_cookie_stub.dart'
    if (dart.library.js_interop) 'session_cookie_web.dart' as impl;

/// قالب مقدار کوکی نشست: ‏`uid:token`
String formatSessionCookie(String uid, String token) => '$uid:$token';

/// پارس مقدار کوکی؛ خروجی null یعنی کوکی کامل/معتبر نیست.
({String uid, String token})? parseSessionCookie(String? raw) {
  if (raw == null) return null;
  final v = raw.trim();
  final i = v.indexOf(':');
  if (i <= 0 || i >= v.length - 1) return null;
  final uid = v.substring(0, i).trim();
  final token = v.substring(i + 1).trim();
  if (uid.isEmpty || token.isEmpty) return null;
  return (uid: uid, token: token);
}

Future<String?> readSessionCookieRaw() => impl.readSessionCookieRaw();

Future<void> writeSessionCookieRaw(String value) =>
    impl.writeSessionCookieRaw(value);

Future<void> clearSessionCookieRaw() => impl.clearSessionCookieRaw();

/// از مرورگر می‌خواهد ذخیرهٔ این origin را «پایدار» کند تا در شرایط فشار
/// حافظه پاک نشود (در PWA نصب‌شده روی صفحهٔ اصلی آیفون معمولاً طبق
/// هیوریستیک WebKit اعطا می‌شود). بی‌صدا و بدون اثر روی بقیهٔ جریان.
Future<void> requestPersistentStorage() async {
  try {
    await impl.requestPersistentStorage();
  } catch (_) {}
}
