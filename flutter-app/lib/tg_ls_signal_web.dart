import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// سیگنال تکمیل ورود تلگرام بین تب‌ها — پیاده‌سازی وب (localStorage).
///
/// تب بازگشتی پس از برقراری نشست، توکن ورود را در این کلید می‌نویسد؛
/// تب مبدأ (صفحهٔ «در انتظار بازگشت از تلگرام») آن را به‌صورت دوره‌ای
/// می‌خواند و پس از مشاهدهٔ توکن خودش، نشست را تازه می‌کند و وارد
/// برنامه می‌شود. localStorage بین همهٔ تب‌های هم‌مبدأ (از جمله
/// Custom Tab و PWA نصب‌شده) مشترک است.
const String _kTgLoginDoneKey = 'bagzadeh_tg_login_done';

JSObject? get _localStorage {
  try {
    return globalContext.getProperty<JSObject>('localStorage'.toJS);
  } catch (_) {
    return null;
  }
}

/// ثبت سیگنال تکمیل ورود با توکن مربوطه.
void tgSignalLoginDone(String token) {
  try {
    _localStorage?.callMethod<JSAny?>('setItem'.toJS, _kTgLoginDoneKey.toJS, token.toJS);
  } catch (_) {}
}

/// خواندن توکن سیگنال تکمیل ورود (اگر ثبت شده باشد).
String? tgReadLoginDone() {
  try {
    return _localStorage
        ?.callMethod<JSString?>('getItem'.toJS, _kTgLoginDoneKey.toJS)
        ?.toDart;
  } catch (_) {
    return null;
  }
}

/// پاک‌کردن سیگنال تکمیل ورود.
void tgClearLoginDone() {
  try {
    _localStorage?.callMethod<JSAny?>('removeItem'.toJS, _kTgLoginDoneKey.toJS);
  } catch (_) {}
}
