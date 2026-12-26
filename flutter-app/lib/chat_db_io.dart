import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'chat_db.dart';

/// پیاده‌سازی بومی SQLite با استفاده از `sqflite` (SQLite داخلی اندروید/iOS،
/// بدون حجم اضافهٔ کتابخانهٔ بومی `.so`).
///
/// روی میزکار/محیط تست (لینوکس/ویندوز) که کانال پلاگین sqflite فعال نیست،
/// به‌طور ایمن `isAvailable = false` برمی‌گرداند تا SharedPreferences پشتیبان شود.
class _SqfliteChatLocalBackend implements ChatLocalBackend {
  static const int _schemaVersion = 1;
  static const String _dbFileName = 'bagzadeh_chat_v1.db';

  Database? _db;
  bool _unavailable = false;
  Future<Database?>? _opening;

  bool get _platformSupported =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  Future<Database?> _open() {
    if (_unavailable || !_platformSupported) return Future<Database?>.value(null);
    if (_db != null) return Future<Database?>.value(_db);
    return _opening ??= _openInternal();
  }

  Future<Database?> _openInternal() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final path = '${dir.path}${Platform.pathSeparator}$_dbFileName';
      final db = await openDatabase(
        path,
        version: _schemaVersion,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS chat_messages (
              bucket TEXT NOT NULL,
              msg_id TEXT NOT NULL,
              ts INTEGER NOT NULL,
              payload TEXT NOT NULL,
              PRIMARY KEY (bucket, msg_id)
            )
          ''');
          await db.execute('''
            CREATE INDEX IF NOT EXISTS idx_chat_bucket_ts
              ON chat_messages(bucket, ts DESC)
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS chat_meta (
              bucket TEXT PRIMARY KEY,
              migrated INTEGER NOT NULL DEFAULT 1
            )
          ''');
        },
        onOpen: (db) async {
          // WAL برای نوشتن سریع‌تر بدون مسدود کردن خواندن‌های هم‌زمان
          try {
            await db.rawQuery('PRAGMA journal_mode=WAL');
          } catch (_) {}
        },
      );
      _db = db;
      return db;
    } catch (e) {
      debugPrint('[ChatDb] SQLite init unavailable, using fallback: $e');
      _unavailable = true;
      return null;
    } finally {
      _opening = null;
    }
  }

  static int _tsOf(Map<String, dynamic> msg) {
    final v = msg['t'];
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  static String _rowIdOf(
    Map<String, dynamic> msg,
    String? idField,
    int fallbackIndex,
  ) {
    if (idField != null && idField.isNotEmpty) {
      final direct = '${msg[idField] ?? ''}';
      if (direct.isNotEmpty) return direct;
    }
    final k = '${msg['k'] ?? ''}';
    if (k.isNotEmpty) return k;
    final id = '${msg['id'] ?? ''}';
    if (id.isNotEmpty) return id;
    return '__idx_${fallbackIndex}_${_tsOf(msg)}';
  }

  @override
  Future<bool> get isAvailable async => (await _open()) != null;

  @override
  Future<List<Map<String, dynamic>>?> readBucket(String bucket) async {
    final db = await _open();
    if (db == null) return null;
    try {
      final meta = await db.query(
        'chat_meta',
        columns: const ['migrated'],
        where: 'bucket = ?',
        whereArgs: [bucket],
        limit: 1,
      );
      if (meta.isEmpty) return null;
      final rows = await db.query(
        'chat_messages',
        columns: const ['payload'],
        where: 'bucket = ?',
        whereArgs: [bucket],
        orderBy: 'ts DESC',
      );
      final out = <Map<String, dynamic>>[];
      for (final r in rows) {
        final raw = r['payload'];
        if (raw is! String || raw.isEmpty) continue;
        try {
          out.add(Map<String, dynamic>.from(jsonDecode(raw) as Map));
        } catch (_) {}
      }
      return out;
    } catch (e) {
      debugPrint('[ChatDb] readBucket($bucket) failed: $e');
      return null;
    }
  }

  @override
  Future<bool> upsertMessages(
    String bucket,
    String idField,
    List<Map<String, dynamic>> messages, {
    int maxItems = 600,
  }) async {
    final db = await _open();
    if (db == null) return false;
    try {
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (var i = 0; i < messages.length; i++) {
          final m = messages[i];
          final id = '${m[idField] ?? ''}';
          if (id.isEmpty) continue;
          final ts = _tsOf(m);
          batch.rawInsert(
            '''
            INSERT INTO chat_messages(bucket, msg_id, ts, payload)
            VALUES(?, ?, ?, ?)
            ON CONFLICT(bucket, msg_id) DO UPDATE SET
              ts = excluded.ts,
              payload = excluded.payload
            WHERE excluded.ts >= chat_messages.ts
            ''',
            [bucket, id, ts, jsonEncode(m)],
          );
        }
        batch.insert(
          'chat_meta',
          {'bucket': bucket, 'migrated': 1},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await batch.commit(noResult: true);
        if (maxItems > 0) {
          await txn.rawDelete(
            '''
            DELETE FROM chat_messages
            WHERE bucket = ? AND msg_id NOT IN (
              SELECT msg_id FROM chat_messages
              WHERE bucket = ?
              ORDER BY ts DESC
              LIMIT ?
            )
            ''',
            [bucket, bucket, maxItems],
          );
        }
      });
      return true;
    } catch (e) {
      debugPrint('[ChatDb] upsertMessages($bucket) failed: $e');
      return false;
    }
  }

  @override
  Future<bool> replaceBucket(
    String bucket,
    List<Map<String, dynamic>> messages,
  ) async {
    final db = await _open();
    if (db == null) return false;
    try {
      await db.transaction((txn) async {
        await txn.delete(
          'chat_messages',
          where: 'bucket = ?',
          whereArgs: [bucket],
        );
        final batch = txn.batch();
        final seen = <String>{};
        for (var i = 0; i < messages.length; i++) {
          final m = messages[i];
          var id = _rowIdOf(m, null, i);
          if (!seen.add(id)) {
            id = '${id}__dup_$i';
            seen.add(id);
          }
          batch.insert(
            'chat_messages',
            {
              'bucket': bucket,
              'msg_id': id,
              'ts': _tsOf(m),
              'payload': jsonEncode(m),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        batch.insert(
          'chat_meta',
          {'bucket': bucket, 'migrated': 1},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await batch.commit(noResult: true);
      });
      return true;
    } catch (e) {
      debugPrint('[ChatDb] replaceBucket($bucket) failed: $e');
      return false;
    }
  }

  @override
  Future<bool> deleteMessage(String bucket, String msgId) async {
    final db = await _open();
    if (db == null || msgId.isEmpty) return false;
    try {
      await db.delete(
        'chat_messages',
        where: 'bucket = ? AND msg_id = ?',
        whereArgs: [bucket, msgId],
      );
      return true;
    } catch (e) {
      debugPrint('[ChatDb] deleteMessage($bucket, $msgId) failed: $e');
      return false;
    }
  }
}

ChatLocalBackend createChatLocalBackend() => _SqfliteChatLocalBackend();
