/// نوتیفیکشن وب (PWA) — سازگار با کروم اندروید (ServiceWorkerRegistration.showNotification)
/// و مرورگرهای دسکتاپ (Notification API).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('Notification')
extension type _BrowserNotification._(JSObject _) implements JSObject {
  external static String get permission;
  external static JSPromise<JSString> requestPermission();
  external factory _BrowserNotification(String title, [JSObject options]);
}

bool _hasNotificationApi() {
  try {
    final n = globalContext.getProperty<JSAny?>('Notification'.toJS);
    return n != null && !n.isUndefinedOrNull;
  } catch (_) {
    return false;
  }
}

Future<bool> _tryServiceWorkerNotification(String title, JSObject opts) async {
  try {
    final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
    if (nav == null) return false;
    final sw = nav.getProperty<JSObject?>('serviceWorker'.toJS);
    if (sw == null) return false;
    final reg = await sw
        .callMethod<JSPromise<JSObject>>('getRegistration'.toJS)
        .toDart
        .timeout(const Duration(seconds: 2));
    if (reg.isUndefinedOrNull) return false;
    await reg
        .callMethod<JSPromise<JSAny?>>('showNotification'.toJS, title.toJS, opts)
        .toDart
        .timeout(const Duration(seconds: 3));
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> showWebNotification(String title, String body) async {
  try {
    if (!_hasNotificationApi()) return;
    if (_BrowserNotification.permission != 'granted') return;
    final opts = JSObject();
    opts['body'] = body.toJS;
    opts['tag'] = 'bgb_${DateTime.now().millisecondsSinceEpoch}'.toJS;
    opts['renotify'] = true.toJS;
    opts['icon'] = '/icons/Icon-192.png'.toJS;
    opts['badge'] = '/icons/Icon-192.png'.toJS;
    // کروم اندروید روی new Notification خطای Illegal constructor می‌دهد؛
    // اول از ServiceWorkerRegistration.showNotification استفاده می‌کنیم.
    final shownViaSw = await _tryServiceWorkerNotification(title, opts);
    if (!shownViaSw) {
      _BrowserNotification(title, opts);
    }
  } catch (_) {}
}

/// مرورگرها نمایش پرامپت مجوز را فقط داخل یک تعامل کاربر می‌پذیرند؛
/// پس با اولین لمس/کلیک صفحه، درخواست مجوز داده می‌شود.
void armPermissionOnFirstTap() {
  try {
    if (!_hasNotificationApi()) return;
    if (_BrowserNotification.permission != 'default') return;
    final doc = globalContext.getProperty<JSObject>('document'.toJS);
    late JSExportedDartFunction jsHandler;
    jsHandler = ((JSAny? _) {
      try {
        doc.callMethod<JSAny?>('removeEventListener'.toJS, 'pointerdown'.toJS, jsHandler, true.toJS);
        _BrowserNotification.requestPermission();
      } catch (_) {}
    }).toJS;
    doc.callMethod<JSAny?>('addEventListener'.toJS, 'pointerdown'.toJS, jsHandler, true.toJS);
  } catch (_) {}
}

Future<void> requestWebPermission() async {
  try {
    if (!_hasNotificationApi()) return;
    if (_BrowserNotification.permission == 'default') {
      await _BrowserNotification.requestPermission().toDart;
    }
  } catch (_) {}
}
