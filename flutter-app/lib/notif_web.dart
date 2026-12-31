/// نوتیفیکشن وب (PWA) + اشتراک واقعی Web Push با کلید VAPID رایگان:
/// سازگار با کروم اندروید (ServiceWorkerRegistration.showNotification)،
/// دسکتاپ، و دریافت اعلان حتی وقتی مرورگر کاملاً بسته است.
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'net_client.dart';
import 'chat_transport.dart';
import 'session.dart';

@JS('Notification')
extension type _BrowserNotification._(JSObject _) implements JSObject {
  external static String get permission;
  external static JSPromise<JSString> requestPermission();
  external factory _BrowserNotification(String title, [JSObject options]);
}

String _lastSubscribedKey = '';
bool _subscribing = false;

bool _hasNotificationApi() {
  try {
    final n = globalContext.getProperty<JSAny?>('Notification'.toJS);
    return n != null && !n.isUndefinedOrNull;
  } catch (_) {
    return false;
  }
}

Uint8List _urlBase64ToUint8List(String base64String) {
  var padded = base64String.replaceAll('-', '+').replaceAll('_', '/');
  while (padded.length % 4 != 0) {
    padded += '=';
  }
  return base64Decode(padded);
}

Future<JSObject?> _getServiceWorkerRegistration() async {
  try {
    final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
    if (nav == null) return null;
    final sw = nav.getProperty<JSObject?>('serviceWorker'.toJS);
    if (sw == null) return null;
    var reg = await sw
        .callMethod<JSPromise<JSObject>>('getRegistration'.toJS)
        .toDart
        .timeout(const Duration(seconds: 2));
    if (reg.isUndefinedOrNull) {
      reg = await sw
          .callMethod<JSPromise<JSObject>>(
              'register'.toJS, '/sw.js'.toJS)
          .toDart
          .timeout(const Duration(seconds: 4));
    }
    if (reg.isUndefinedOrNull) return null;
    return reg;
  } catch (_) {
    return null;
  }
}

bool _openListenerArmed = false;

/// شنوندهٔ کلیک روی نوتیف مرورگر وقتی برنامه در همین تب باز است:
/// Service Worker پیام bgb-open (کانال و همتای چت خصوصی) می‌فرستد و برنامه
/// مستقیم همان گفتگو را باز می‌کند (بدون ریلود صفحه).
void armOpenListener(void Function(String channel, String peer) onOpen) {
  try {
    if (_openListenerArmed) return;
    _openListenerArmed = true;
    final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
    if (nav == null || nav.isUndefinedOrNull) return;
    final sw = nav.getProperty<JSObject?>('serviceWorker'.toJS);
    if (sw == null || sw.isUndefinedOrNull) return;
    final handler = ((JSObject ev) {
      try {
        final d = ev.getProperty<JSObject?>('data'.toJS);
        if (d == null || d.isUndefinedOrNull) return;
        final type = d.getProperty<JSString?>('type'.toJS)?.toDart ?? '';
        if (type != 'bgb-open') return;
        final ch = d.getProperty<JSString?>('ch'.toJS)?.toDart ?? '';
        final u = d.getProperty<JSString?>('u'.toJS)?.toDart ?? '';
        if (ch.isNotEmpty) onOpen(ch, u);
      } catch (_) {}
    }).toJS;
    sw.callMethod<JSAny?>('addEventListener'.toJS, 'message'.toJS, handler);
  } catch (_) {}
}

Future<bool> _tryServiceWorkerNotification(String title, JSObject opts) async {
  try {
    final reg = await _getServiceWorkerRegistration();
    if (reg == null) return false;
    await reg
        .callMethod<JSPromise<JSAny?>>('showNotification'.toJS, title.toJS, opts)
        .toDart
        .timeout(const Duration(seconds: 3));
    return true;
  } catch (_) {
    return false;
  }
}

bool _isTabFocused() {
  try {
    final doc = globalContext.getProperty<JSObject?>('document'.toJS);
    if (doc == null || doc.isUndefinedOrNull) return false;
    final vis = doc.getProperty<JSString?>('visibilityState'.toJS)?.toDart ?? '';
    final focused = doc.callMethod<JSBoolean>('hasFocus'.toJS).toDart;
    return vis == 'visible' && focused;
  } catch (_) {
    return false;
  }
}

Future<void> showWebNotification(String title, String body,
    {String channel = '', String peer = ''}) async {
  try {
    if (!_hasNotificationApi()) return;
    if (_BrowserNotification.permission != 'granted') return;
    // وقتی کاربر الان در حال دیدن همین برنامه است، نوتیف تکراری نمایش نده
    if (channel != 'call' && _isTabFocused()) return;
    final opts = JSObject();
    final isCall = channel == 'call';
    opts['body'] = body.toJS;
    opts['tag'] = (channel.isNotEmpty ? 'bgb-$channel' : 'bgb-msg').toJS;
    // دادهٔ کلیک: Service Worker با همین‌ها دقیقاً همان گفتگو را باز می‌کند
    final ndata = JSObject();
    ndata['ch'] = channel.toJS;
    ndata['u'] = peer.toJS;
    opts['data'] = ndata;
    opts['renotify'] = isCall.toJS;
    opts['icon'] = '/icons/Icon-192.png'.toJS;
    opts['badge'] = '/icons/badge-96.png'.toJS;
    final shownViaSw = await _tryServiceWorkerNotification(title, opts);
    if (!shownViaSw) {
      _BrowserNotification(title, opts);
    }
  } catch (_) {}
}

/// اشتراک خودکار در Web Push (VAPID) — پس از گرفتن مجوز Notification،
/// حتی اگر کاربر مرورگر/PWA را کاملاً ببندد، اعلان پیام‌ها و تماس‌ها نمایش داده می‌شود.
Future<void> ensureWebPushSubscribed(String uid) async {
  final cleanUid = uid.trim();
  if (cleanUid.isEmpty) return;
  if (_subscribing) return;
  if (!_hasNotificationApi()) return;
  if (_BrowserNotification.permission != 'granted') return;
  if (_lastSubscribedKey == cleanUid) return;

  _subscribing = true;
  try {
    final reg = await _getServiceWorkerRegistration();
    if (reg == null) return;
    final pm = reg.getProperty<JSObject?>('pushManager'.toJS);
    if (pm == null || pm.isUndefinedOrNull) return;

    final apiBase = (ChatBackendConfig.resolvedApiBase() ??
            'https://shajare.payeshschool.ir/api')
        .replaceAll(RegExp(r'/+$'), '');

    var sub = await pm
        .callMethod<JSPromise<JSAny?>>('getSubscription'.toJS)
        .toDart
        .timeout(const Duration(seconds: 3));

    if (sub == null || sub.isUndefinedOrNull) {
      final keyResp = await Net.client.get(Uri.parse('$apiBase/push/vapid-public-key'))
          .timeout(const Duration(seconds: 6));
      if (keyResp.statusCode != 200) return;
      final kj = jsonDecode(keyResp.body) as Map<String, dynamic>;
      final pubKey = '${kj['publicKey'] ?? ''}'.trim();
      if (pubKey.isEmpty) return;
      final keyBytes = _urlBase64ToUint8List(pubKey);
      final opts = JSObject();
      opts['userVisibleOnly'] = true.toJS;
      opts['applicationServerKey'] = keyBytes.toJS;
      sub = await pm
          .callMethod<JSPromise<JSAny?>>('subscribe'.toJS, opts)
          .toDart
          .timeout(const Duration(seconds: 8));
      if (sub == null || sub.isUndefinedOrNull) return;
    }

    final subObj = sub as JSObject;
    final jsonAny = subObj.callMethod<JSObject>('toJSON'.toJS);
    final jsonStr = globalContext
        .getProperty<JSObject>('JSON'.toJS)
        .callMethod<JSString>('stringify'.toJS, jsonAny)
        .toDart;
    final subMap = jsonDecode(jsonStr);

    final postResp = await Net.client.post(
          Uri.parse('$apiBase/push/subscribe'),
          headers: {'Content-Type': 'application/json', 'X-User-Id': cleanUid, if (Session.authToken.isNotEmpty) 'X-Session-Token': Session.authToken},
          body: jsonEncode({'uid': cleanUid, 'subscription': subMap}),
        )
        .timeout(const Duration(seconds: 8));
    if (postResp.statusCode == 200) {
      _lastSubscribedKey = cleanUid;
    }
  } catch (_) {
  } finally {
    _subscribing = false;
  }
}

/// مرورگرها نمایش پرامپت مجوز را فقط داخل یک تعامل کاربر می‌پذیرند؛
/// پس با اولین لمس/کلیک صفحه، درخواست مجوز و بلافاصله اشتراک Web Push انجام می‌شود.
void armPermissionOnFirstTap([String uid = '']) {
  try {
    if (!_hasNotificationApi()) return;
    if (_BrowserNotification.permission == 'granted') {
      ensureWebPushSubscribed(uid);
      return;
    }
    if (_BrowserNotification.permission != 'default') return;
    final doc = globalContext.getProperty<JSObject>('document'.toJS);
    late JSExportedDartFunction jsHandler;
    jsHandler = ((JSAny? _) {
      try {
        doc.callMethod<JSAny?>('removeEventListener'.toJS, 'pointerdown'.toJS, jsHandler, true.toJS);
        _BrowserNotification.requestPermission().toDart.then((res) {
          if (res.toDart == 'granted') {
            ensureWebPushSubscribed(uid);
          }
        });
      } catch (_) {}
    }).toJS;
    doc.callMethod<JSAny?>('addEventListener'.toJS, 'pointerdown'.toJS, jsHandler, true.toJS);
  } catch (_) {}
}

Future<void> requestWebPermission([String uid = '']) async {
  try {
    if (!_hasNotificationApi()) return;
    if (_BrowserNotification.permission == 'default') {
      final res = await _BrowserNotification.requestPermission().toDart;
      if (res.toDart == 'granted') {
        await ensureWebPushSubscribed(uid);
      }
    } else if (_BrowserNotification.permission == 'granted') {
      await ensureWebPushSubscribed(uid);
    }
  } catch (_) {}
}

/// ذخیرهٔ امن کلید و شناسه کاربر در IndexedDB محلی مرورگر تا Service Worker
/// بتواند پیام‌های رمزنگاری‌شدهٔ BGB1 را کاملاً سمت کلاینت رمزگشایی کند (بدون رمزگشایی در سرور).
void saveSwConfig(String uid, String secret) {
  try {
    if (uid.isEmpty || secret.isEmpty) return;
    final idb = globalContext.getProperty<JSObject?>('indexedDB'.toJS);
    if (idb == null || idb.isUndefinedOrNull) return;
    final req = idb.callMethod<JSObject>('open'.toJS, 'bgb_sw_cfg'.toJS, 1.toJS);
    req['onupgradeneeded'] = ((JSObject ev) {
      try {
        final db = (ev.getProperty<JSObject>('target'.toJS)).getProperty<JSObject>('result'.toJS);
        db.callMethod<JSAny?>('createObjectStore'.toJS, 'kv'.toJS);
      } catch (_) {}
    }).toJS;
    req['onsuccess'] = ((JSObject ev) {
      try {
        final db = (ev.getProperty<JSObject>('target'.toJS)).getProperty<JSObject>('result'.toJS);
        final tx = db.callMethod<JSObject>('transaction'.toJS, 'kv'.toJS, 'readwrite'.toJS);
        final st = tx.callMethod<JSObject>('objectStore'.toJS, 'kv'.toJS);
        st.callMethod<JSAny?>('put'.toJS, uid.toJS, 'uid'.toJS);
        st.callMethod<JSAny?>('put'.toJS, secret.toJS, 'secret'.toJS);
      } catch (_) {}
    }).toJS;
  } catch (_) {}
}
