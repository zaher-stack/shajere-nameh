import 'dart:convert';

import 'package:bagzadeh_baneh/chat.dart';
import 'package:bagzadeh_baneh/chat_db.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryChatBackend implements ChatLocalBackend {
  bool available = true;
  final Map<String, List<Map<String, dynamic>>> buckets = {};
  int upsertCalls = 0;
  int replaceCalls = 0;
  int deleteCalls = 0;

  @override
  Future<bool> get isAvailable async => available;

  @override
  Future<List<Map<String, dynamic>>?> readBucket(String bucket) async {
    if (!available) return null;
    final list = buckets[bucket];
    if (list == null) return null;
    return list.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  @override
  Future<bool> upsertMessages(
    String bucket,
    String idField,
    List<Map<String, dynamic>> messages, {
    int maxItems = 600,
  }) async {
    if (!available) return false;
    upsertCalls++;
    final existing = buckets[bucket] ?? <Map<String, dynamic>>[];
    final best = <String, Map<String, dynamic>>{};
    for (final m in [...existing, ...messages]) {
      final id = '${m[idField] ?? ''}';
      if (id.isEmpty) continue;
      final prev = best[id];
      if (prev == null ||
          ((m['t'] ?? 0) as num) >= ((prev['t'] ?? 0) as num)) {
        best[id] = Map<String, dynamic>.from(m);
      }
    }
    final merged = best.values.toList()
      ..sort((a, b) => ((b['t'] ?? 0) as num).compareTo((a['t'] ?? 0) as num));
    buckets[bucket] = maxItems > 0 ? merged.take(maxItems).toList() : merged;
    return true;
  }

  @override
  Future<bool> replaceBucket(
    String bucket,
    List<Map<String, dynamic>> messages,
  ) async {
    if (!available) return false;
    replaceCalls++;
    buckets[bucket] =
        messages.map((e) => Map<String, dynamic>.from(e)).toList();
    return true;
  }

  @override
  Future<bool> deleteMessage(String bucket, String msgId) async {
    if (!available || msgId.isEmpty) return false;
    deleteCalls++;
    final existing = buckets[bucket];
    if (existing == null) return false;
    buckets[bucket] = existing
        .where((m) => '${m['k'] ?? ''}' != msgId && '${m['id'] ?? ''}' != msgId)
        .toList();
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _InMemoryChatBackend db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ChatService.resetMemoryCacheForTesting();
    db = _InMemoryChatBackend();
    ChatDb.backendOverride = db;
  });

  tearDown(() {
    ChatService.resetMemoryCacheForTesting();
    ChatDb.backendOverride = null;
  });

  test('migrates legacy SharedPreferences bucket losslessly and removes old key',
      () async {
    final legacy = [
      {'k': 'm2', 't': 200, 'x': 'جدید'},
      {'k': 'm1', 't': 100, 'x': 'قدیمی'},
    ];
    SharedPreferences.setMockInitialValues({'chat_room1': jsonEncode(legacy)});

    final loaded = await ChatService.loadLocal('chat_room1');
    expect(loaded.map((m) => m['k']).toList(), ['m2', 'm1']);
    expect(db.buckets['chat_room1']?.length, 2);
    expect(db.replaceCalls, 1);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('chat_room1'), isNull);
  });

  test('retains SharedPreferences key when DB backend is unavailable', () async {
    db.available = false;
    final legacy = [
      {'k': 'm1', 't': 100, 'x': 'پیام'},
    ];
    SharedPreferences.setMockInitialValues({'chat_room2': jsonEncode(legacy)});

    final loaded = await ChatService.loadLocal('chat_room2');
    expect(loaded.map((m) => m['k']).toList(), ['m1']);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('chat_room2'), isNotNull);
  });

  test('mergeAndSaveLocal uses incremental upsert instead of full replace',
      () async {
    db.buckets['chat_room3'] = [
      {'k': 'm1', 't': 100, 'x': 'اول'},
    ];

    final merged = await ChatService.mergeAndSaveLocal('chat_room3', 'k', [
      {'k': 'm2', 't': 200, 'x': 'دوم'},
    ]);
    expect(merged.map((m) => m['k']).toList(), ['m2', 'm1']);
    expect(db.upsertCalls, 1);
    expect(db.replaceCalls, 0);
  });

  test('pending debounced delete is flushed before incremental upsert', () async {
    db.buckets['chat_room4'] = [
      {'k': 'm2', 't': 200, 'x': 'باقی'},
      {'k': 'm1', 't': 100, 'x': 'حذف‌شده'},
    ];

    // User deletes m1 (debounced replace queued)
    await ChatService.saveLocal('chat_room4', [
      {'k': 'm2', 't': 200, 'x': 'باقی'},
    ]);
    // Immediately afterwards m3 arrives via mergeAndSaveLocal
    final merged = await ChatService.mergeAndSaveLocal('chat_room4', 'k', [
      {'k': 'm3', 't': 300, 'x': 'تازه'},
    ]);
    expect(merged.map((m) => m['k']).toList(), ['m3', 'm2']);
    expect(db.buckets['chat_room4']?.map((m) => m['k']).toList(), ['m3', 'm2']);
  });

  test('deleteLocalMessage removes only target row', () async {
    db.buckets['chat_room5'] = [
      {'k': 'm2', 't': 200, 'x': 'دوم'},
      {'k': 'm1', 't': 100, 'x': 'اول'},
    ];

    await ChatService.deleteLocalMessage('chat_room5', 'k', 'm1');
    expect(db.deleteCalls, 1);
    expect(db.buckets['chat_room5']?.map((m) => m['k']).toList(), ['m2']);
    final reloaded = await ChatService.loadLocal('chat_room5');
    expect(reloaded.map((m) => m['k']).toList(), ['m2']);
  });

  test('caps merged bucket at 600 newest messages sorted descending', () async {
    final batch = List<Map<String, dynamic>>.generate(
      650,
      (i) => {'k': 'm$i', 't': i, 'x': 'msg $i'},
    );
    final merged = await ChatService.mergeAndSaveLocal('chat_cap', 'k', batch);
    expect(merged.length, 600);
    expect(merged.first['k'], 'm649');
    expect(merged.last['k'], 'm50');
    expect(db.buckets['chat_cap']?.length, 600);
  });
}
