/// نوتیفیکشن وب (PWA) با Notification API مرورگر — بدون هیچ پکیج اضافه.
/// فقط روی وب لود می‌شود (conditional import با dart.library.html).
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_util' as jsu;

@JS('Notification')
extension type _BrowserNotification._(JSObject _) implements JSObject {
  external static String get permission;
  external static JSPromise<JSString> requestPermission();
  external factory _BrowserNotification(String title, [JSObject options]);
}

Future<void> showWebNotification(String title, String body) async {
  try {
    if (_BrowserNotification.permission != 'granted') return;
    final opts = jsu.jsify({'body': body, 'tag': 'chat'}) as JSObject;
    _BrowserNotification(title, opts);
  } catch (_) {}
}

/// مرورگرها نمایش پرامپت مجوز را فقط داخل یک تعامل کاربر می‌پذیرند؛
/// پس با اولین لمس/کلیک صفحه، درخواست مجوز داده می‌شود.
void armPermissionOnFirstTap() {
  try {
    if (_BrowserNotification.permission != 'default') return;
    void handler(html.Event _) {
      html.document.removeEventListener('pointerdown', handler, true);
      try {
        // ignore: discarded_futures
        _BrowserNotification.requestPermission();
      } catch (_) {}
    }

    html.document.addEventListener('pointerdown', handler, true);
  } catch (_) {}
}

Future<void> requestWebPermission() async {
  try {
    if (_BrowserNotification.permission == 'default') {
      await _BrowserNotification.requestPermission().toDart;
    }
  } catch (_) {}
}
