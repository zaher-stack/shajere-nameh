import 'dart:async';
import 'dart:convert';

import 'package:bagzadeh_baneh/chat_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _payload(String k) =>
    <String, dynamic>{'k': k, 't': 1, 'body': 'x-$k'};

Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

Future<List<Map<String, dynamic>>> _stored() async {
  final prefs = await _prefs();
  final raw = prefs.getString('chat_outbox_v2');
  if (raw == null || raw.isEmpty) return [];
  return (jsonDecode(raw) as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await _prefs();
    await prefs.reload();
    await prefs.remove('chat_outbox_v2');
    await prefs.remove('chat_outbox_v2_corrupt');
  });

  test('enqueue persists and de-duplicates by client id', () async {
    expect(await OutboxQueue.enqueue('public', _payload('m1')), isNotEmpty);
    expect(await OutboxQueue.enqueue('public', _payload('m1')), isNotEmpty);
    expect(await OutboxQueue.pendingCount(), 1);
    final stored = await _stored();
    expect(stored.single['cid'], 'm1');
    expect(stored.single['st'], 'queued');
    expect(OutboxQueue.pendingNotifier.value, 1);
  });

  test('concurrent enqueues lose nothing', () async {
    await Future.wait([
      for (var i = 0; i < 30; i++)
        OutboxQueue.enqueue('public', _payload('c$i')),
    ]);
    expect(await OutboxQueue.pendingCount(), 30);
  });

  test('enqueue during flush survives the flush', () async {
    await OutboxQueue.enqueue('public', _payload('first'));
    final gate = Completer<void>();
    final senderEntered = Completer<void>();
    final flushFuture = OutboxQueue.flush((ch, p) async {
      if (!senderEntered.isCompleted) senderEntered.complete();
      await gate.future;
      return const SendOutcome.ok();
    });
    await senderEntered.future.timeout(const Duration(seconds: 5));
    await OutboxQueue.enqueue('public', _payload('second'));
    gate.complete();
    await flushFuture;
    expect(await OutboxQueue.pendingCount(), 1);
    expect((await _stored()).single['cid'], 'second');
  });

  test('failed send keeps item with attempts incremented', () async {
    await OutboxQueue.enqueue('public', _payload('keep'));
    await OutboxQueue.flush((ch, p) async => const SendOutcome.transportFail());
    final stored = await _stored();
    expect(stored.single['cid'], 'keep');
    expect(stored.single['st'], 'queued');
    expect(stored.single['attempts'], 1);
    expect(stored.single['lastError'], 'send_failed');
    expect(await OutboxQueue.pendingCount(), 1);
  });

  test('successful send removes only that item', () async {
    await OutboxQueue.enqueue('public', _payload('a'));
    await OutboxQueue.enqueue('public', _payload('b'));
    await OutboxQueue.flush((ch, p) async => p['k'] == 'a' ? const SendOutcome.ok() : const SendOutcome.transportFail());
    final stored = await _stored();
    expect(stored.map((e) => e['cid']).toList(), ['b']);
  });

  test('capacity is explicit: 501st is rejected, nothing dropped', () async {
    for (var i = 0; i < OutboxQueue.maxItems; i++) {
      expect(await OutboxQueue.enqueue('public', _payload('k$i')), isNotEmpty);
    }
    expect(await OutboxQueue.enqueue('public', _payload('overflow')), isEmpty);
    expect(await OutboxQueue.pendingCount(), OutboxQueue.maxItems);
    final stored = await _stored();
    expect(stored.first['cid'], 'k0');
  });

  test('corrupt storage is backed up, not silently wiped', () async {
    final prefs = await _prefs();
    await prefs.setString('chat_outbox_v2', 'broken{{json');
    expect(await OutboxQueue.load(), isEmpty);
    expect(prefs.getString('chat_outbox_v2_corrupt'), 'broken{{json');
    expect(await OutboxQueue.enqueue('public', _payload('after')), isNotEmpty);
    expect(prefs.getString('chat_outbox_v2_corrupt'), 'broken{{json');
    expect(await OutboxQueue.pendingCount(), 1);
  });

  test('sending state left by a killed process is retried', () async {
    final prefs = await _prefs();
    await prefs.setString(
      'chat_outbox_v2',
      jsonEncode([
        {
          'ch': 'public',
          'p': _payload('stuck'),
          'cid': 'stuck',
          'st': 'sending',
          'attempts': 1,
          'queuedAt': 1,
        }
      ]),
    );
    final sent = <String>[];
    await OutboxQueue.flush((ch, p) async {
      sent.add('${p['k']}');
      return const SendOutcome.ok();
    });
    expect(sent, ['stuck']);
    expect(await OutboxQueue.pendingCount(), 0);
  });

  test('concurrent flush calls are single-flight', () async {
    await OutboxQueue.enqueue('public', _payload('one'));
    await OutboxQueue.enqueue('public', _payload('two'));
    final calls = <String>[];
    Future<SendOutcome> sender(String ch, Map<String, dynamic> p) async {
      calls.add('${p['k']}');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return const SendOutcome.ok();
    }

    await Future.wait([OutboxQueue.flush(sender), OutboxQueue.flush(sender)]);
    expect(calls.length, 2);
    expect(await OutboxQueue.pendingCount(), 0);
  });
}
