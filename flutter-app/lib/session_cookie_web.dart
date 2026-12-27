/// پیاده‌سازی وبِ لایهٔ کوکی نشست + درخواست ذخیرهٔ پایدار (Storage API).
/// قرارداد و علت‌ها: session_cookie.dart و chat-server/CONNECTION-FREEZE.md
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

const String _cookieName = 'bzb_session';
const int _cookieMaxAge = 7776000; // ‏۹۰ روز؛ هم‌مدت نشست سرور

JSObject? _doc() {
  try {
    return globalContext.getProperty<JSObject?>('document'.toJS);
  } catch (_) {
    return null;
  }
}

/// روی هر دو زیردامنهٔ payeshschool.ir کوکی مشترک است تا نشست بین
/// دامنهٔ اصلی و آینه هم بازیابی شود؛ روی IP ‏host-only می‌ماند.
String _domainPart() {
  try {
    final loc = globalContext.getProperty<JSObject?>('location'.toJS);
    final host =
        (loc?.getProperty<JSString?>('hostname'.toJS)?.toDart ?? '')
            .toLowerCase();
    return host.endsWith('.payeshschool.ir')
        ? '; Domain=.payeshschool.ir'
        : '';
  } catch (_) {
    return '';
  }
}

Future<String?> readSessionCookieRaw() async {
  try {
    final doc = _doc();
    final cookie = doc?.getProperty<JSString?>('cookie'.toJS)?.toDart ?? '';
    for (final part in cookie.split(';')) {
      final p = part.trim();
      if (p.startsWith('$_cookieName=')) {
        return p.substring(_cookieName.length + 1);
      }
    }
  } catch (_) {}
  return null;
}

Future<void> writeSessionCookieRaw(String value) async {
  try {
    _doc()?.setProperty(
        'cookie'.toJS,
        '$_cookieName=$value; Path=/${_domainPart()}; '
                'Max-Age=$_cookieMaxAge; SameSite=Lax; Secure'
            .toJS);
  } catch (_) {}
}

Future<void> clearSessionCookieRaw() async {
  try {
    final doc = _doc();
    if (doc == null) return;
    // هر دو شکل (با و بدون Domain) پاک می‌شوند تا هیچ نسخه‌ای جا نماند.
    doc.setProperty(
        'cookie'.toJS, '$_cookieName=; Path=/; Max-Age=0; SameSite=Lax; Secure'.toJS);
    doc.setProperty(
        'cookie'.toJS,
        '$_cookieName=; Path=/${_domainPart()}; Max-Age=0; SameSite=Lax; Secure'
            .toJS);
  } catch (_) {}
}

/// «ذخیرهٔ پایدار» از WebKit: اگر origin در این حالت باشد، در پاک‌سازی‌های
/// دوره‌ای/فشار حافظه مستثنی می‌شود. WebKit این را بر اساس هیوریستیک‌هایی
/// مثل «بازشدن به‌صورت Home Screen Web App» اعطا می‌کند.
Future<bool> requestPersistentStorage() async {
  try {
    final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
    final storage = nav?.getProperty<JSObject?>('storage'.toJS);
    if (storage == null || storage.isUndefinedOrNull) return false;
    final persistedFn = storage.getProperty<JSFunction?>('persisted'.toJS);
    if (persistedFn != null && !persistedFn.isUndefinedOrNull) {
      final already =
          await persistedFn.callAsFunction<JSPromise<JSBoolean>>(storage).toDart;
      if (already.toDart) return true;
    }
    final persistFn = storage.getProperty<JSFunction?>('persist'.toJS);
    if (persistFn == null || persistFn.isUndefinedOrNull) return false;
    final granted =
        await persistFn.callAsFunction<JSPromise<JSBoolean>>(storage).toDart;
    return granted.toDart;
  } catch (_) {
    return false;
  }
}
