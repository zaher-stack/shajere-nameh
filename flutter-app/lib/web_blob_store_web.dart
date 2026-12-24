import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

/// ذخیرهٔ ماندگار فایل‌های باینری روی وب با IndexedDB (ظرفیت صدها مگابایت،
/// بدون سقف ~۵ مگابایتی localStorage و بدون افزایش ۳۳٪ حجم ناشی از base64).
/// پیاده‌سازی خالص با `dart:js_interop` (بدون هیچ پکیج اضافی).
class WebBlobStore {
  WebBlobStore._();

  static const String _dbName = 'bagzadeh_cache_v1';
  static const String _storeName = 'blobs';
  static JSObject? _cachedDb;

  static Future<JSObject?> _openDb() async {
    if (_cachedDb != null) return _cachedDb;
    try {
      final idb = globalContext.getProperty<JSObject?>('indexedDB'.toJS);
      if (idb == null) return null;
      final req = idb.callMethod<JSObject>(
        'open'.toJS,
        _dbName.toJS,
        1.toJS,
      );
      final c = Completer<JSObject?>();
      req.setProperty(
        'onupgradeneeded'.toJS,
        ((JSObject ev) {
          try {
            final db = req.getProperty<JSObject>('result'.toJS);
            final names = db.getProperty<JSObject>('objectStoreNames'.toJS);
            final has = names
                .callMethod<JSBoolean>('contains'.toJS, _storeName.toJS)
                .toDart;
            if (!has) {
              db.callMethod<JSObject>('createObjectStore'.toJS, _storeName.toJS);
            }
          } catch (_) {}
        }).toJS,
      );
      req.setProperty(
        'onsuccess'.toJS,
        ((JSObject ev) {
          final db = req.getProperty<JSObject?>('result'.toJS);
          _cachedDb = db;
          if (!c.isCompleted) c.complete(db);
        }).toJS,
      );
      req.setProperty(
        'onerror'.toJS,
        ((JSObject ev) {
          if (!c.isCompleted) c.complete(null);
        }).toJS,
      );
      req.setProperty(
        'onblocked'.toJS,
        ((JSObject ev) {
          if (!c.isCompleted) c.complete(null);
        }).toJS,
      );
      return await c.future.timeout(const Duration(seconds: 5), onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> getBytes(String key) async {
    final db = await _openDb();
    if (db == null) return null;
    try {
      final tx = db.callMethod<JSObject>(
        'transaction'.toJS,
        _storeName.toJS,
        'readonly'.toJS,
      );
      final store = tx.callMethod<JSObject>('objectStore'.toJS, _storeName.toJS);
      final req = store.callMethod<JSObject>('get'.toJS, key.toJS);
      final c = Completer<Uint8List?>();
      req.setProperty(
        'onsuccess'.toJS,
        ((JSObject ev) {
          try {
            final res = req.getProperty<JSAny?>('result'.toJS);
            if (res == null || res.isUndefinedOrNull) {
              if (!c.isCompleted) c.complete(null);
              return;
            }
            if (res.isA<JSUint8Array>()) {
              if (!c.isCompleted) c.complete((res as JSUint8Array).toDart);
              return;
            }
            if (res.isA<JSArrayBuffer>()) {
              if (!c.isCompleted) {
                c.complete((res as JSArrayBuffer).toDart.asUint8List());
              }
              return;
            }
            if (!c.isCompleted) c.complete(null);
          } catch (_) {
            if (!c.isCompleted) c.complete(null);
          }
        }).toJS,
      );
      req.setProperty(
        'onerror'.toJS,
        ((JSObject ev) {
          if (!c.isCompleted) c.complete(null);
        }).toJS,
      );
      return await c.future.timeout(const Duration(seconds: 5), onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> putBytes(String key, Uint8List data) async {
    final db = await _openDb();
    if (db == null) return false;
    try {
      final tx = db.callMethod<JSObject>(
        'transaction'.toJS,
        _storeName.toJS,
        'readwrite'.toJS,
      );
      final store = tx.callMethod<JSObject>('objectStore'.toJS, _storeName.toJS);
      final c = Completer<bool>();
      // کپی باینری مستقل (buffer) تا انتقال حافظه همیشه ایمن باشد
      final jsBytes = Uint8List.fromList(data).toJS;
      store.callMethod<JSObject>('put'.toJS, jsBytes, key.toJS);
      tx.setProperty(
        'oncomplete'.toJS,
        ((JSObject ev) {
          if (!c.isCompleted) c.complete(true);
        }).toJS,
      );
      tx.setProperty(
        'onerror'.toJS,
        ((JSObject ev) {
          if (!c.isCompleted) c.complete(false);
        }).toJS,
      );
      tx.setProperty(
        'onabort'.toJS,
        ((JSObject ev) {
          if (!c.isCompleted) c.complete(false);
        }).toJS,
      );
      return await c.future.timeout(const Duration(seconds: 10), onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> deleteKey(String key) async {
    final db = await _openDb();
    if (db == null) return false;
    try {
      final tx = db.callMethod<JSObject>(
        'transaction'.toJS,
        _storeName.toJS,
        'readwrite'.toJS,
      );
      final store = tx.callMethod<JSObject>('objectStore'.toJS, _storeName.toJS);
      final c = Completer<bool>();
      store.callMethod<JSObject>('delete'.toJS, key.toJS);
      tx.setProperty(
        'oncomplete'.toJS,
        ((JSObject ev) {
          if (!c.isCompleted) c.complete(true);
        }).toJS,
      );
      tx.setProperty(
        'onerror'.toJS,
        ((JSObject ev) {
          if (!c.isCompleted) c.complete(false);
        }).toJS,
      );
      return await c.future.timeout(const Duration(seconds: 5), onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }
}
