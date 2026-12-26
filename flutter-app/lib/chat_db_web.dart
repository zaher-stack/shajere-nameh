import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'chat_db.dart';

/// پیاده‌سازی وب با IndexedDB خالص (`dart:js_interop`، بدون نیاز به WASM/پکیج اضافه
/// و بدون محدودیت ~۵ مگابایتی localStorage).
class _IndexedDbChatLocalBackend implements ChatLocalBackend {
  static const String _dbName = 'bagzadeh_chat_v1';
  static const String _storeName = 'buckets';
  JSObject? _cachedDb;
  bool _unavailable = false;

  Future<JSObject?> _openDb() async {
    if (_unavailable) return null;
    if (_cachedDb != null) return _cachedDb;
    try {
      final idb = globalContext.getProperty<JSObject?>('indexedDB'.toJS);
      if (idb == null) {
        _unavailable = true;
        return null;
      }
      final req = idb.callMethod<JSObject>('open'.toJS, _dbName.toJS, 1.toJS);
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
      final db = await c.future
          .timeout(const Duration(seconds: 5), onTimeout: () => null);
      if (db == null) _unavailable = true;
      return db;
    } catch (_) {
      _unavailable = true;
      return null;
    }
  }

  @override
  Future<bool> get isAvailable async => (await _openDb()) != null;

  @override
  Future<List<Map<String, dynamic>>?> readBucket(String bucket) async {
    final db = await _openDb();
    if (db == null) return null;
    try {
      final tx = db.callMethod<JSObject>(
        'transaction'.toJS,
        _storeName.toJS,
        'readonly'.toJS,
      );
      final store = tx.callMethod<JSObject>('objectStore'.toJS, _storeName.toJS);
      final req = store.callMethod<JSObject>('get'.toJS, bucket.toJS);
      final c = Completer<List<Map<String, dynamic>>?>();
      req.setProperty(
        'onsuccess'.toJS,
        ((JSObject ev) {
          try {
            final res = req.getProperty<JSAny?>('result'.toJS);
            if (res == null || res.isUndefinedOrNull) {
              if (!c.isCompleted) c.complete(null);
              return;
            }
            if (res.isA<JSString>()) {
              final raw = (res as JSString).toDart;
              final list = (jsonDecode(raw) as List)
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .toList();
              if (!c.isCompleted) c.complete(list);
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
      return await c.future
          .timeout(const Duration(seconds: 5), onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> replaceBucket(
    String bucket,
    List<Map<String, dynamic>> messages,
  ) async {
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
      store.callMethod<JSObject>('put'.toJS, jsonEncode(messages).toJS, bucket.toJS);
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
      return await c.future
          .timeout(const Duration(seconds: 10), onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> upsertMessages(
    String bucket,
    String idField,
    List<Map<String, dynamic>> messages, {
    int maxItems = 600,
  }) async {
    final existing = (await readBucket(bucket)) ?? const <Map<String, dynamic>>[];
    final best = <String, Map<String, dynamic>>{};
    for (final m in [...existing, ...messages]) {
      final id = '${m[idField] ?? ''}';
      if (id.isEmpty) continue;
      final prev = best[id];
      if (prev == null ||
          ((m['t'] ?? 0) as num) >= ((prev['t'] ?? 0) as num)) {
        best[id] = m;
      }
    }
    final merged = best.values.toList()
      ..sort((a, b) => ((b['t'] ?? 0) as num).compareTo((a['t'] ?? 0) as num));
    final capped = maxItems > 0 ? merged.take(maxItems).toList() : merged;
    return replaceBucket(bucket, capped);
  }

  @override
  Future<bool> deleteMessage(String bucket, String msgId) async {
    if (msgId.isEmpty) return false;
    final existing = await readBucket(bucket);
    if (existing == null) return false;
    final next = existing
        .where((m) => '${m['k'] ?? ''}' != msgId && '${m['id'] ?? ''}' != msgId)
        .toList();
    return replaceBucket(bucket, next);
  }
}

ChatLocalBackend createChatLocalBackend() => _IndexedDbChatLocalBackend();
