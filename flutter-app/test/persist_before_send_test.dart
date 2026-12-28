import 'dart:async';
import 'dart:convert';

import 'package:bagzadeh_baneh/chat.dart';
import 'package:bagzadeh_baneh/chat_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

Map<String, dynamic> _payload(String k, {String x = 'x'}) =>
    <String, dynamic>{'k': k, 't': 1, 'x': x};

Future<List<Map<String, dynamic>>> _stored() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString('chat_outbox_v2');
  if (raw == null || raw.isEmpty) return [];
  return (jsonDecode(raw) as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
}

class _CapSink implements WebSocketSink {
  final sent = <dynamic>[];
  @override
  Future add(dynamic data) async {
    sent.add(data);
  }

  @override
  Future addStream(Stream<dynamic> stream) => Future<void>.value();
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future close([int? closeCode, String? closeReason]) => Future<void>.value();
  @override
  Future<void> get done => Future<void>.value();
}

class _CapChannel with StreamChannelMixin<dynamic> implements WebSocketChannel {
  final controller = StreamController<dynamic>();
  final _CapSink capSink = _CapSink();
  @override
  Stream<dynamic> get stream => controller.stream;
  @override
  WebSocketSink get sink => capSink;
  @override
  Future<dynamic> get ready => Future<dynamic>.value();
  @override
  String? get protocol => null;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'api_host_chosen_v1': 'shajare.payeshschool.ir',
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await prefs.remove('chat_outbox_v2');
    await prefs.remove('chat_outbox_v2_corrupt');
  });

  // باگ vpn1-test-1: پیام روی سوکت زامبی ساخته شد و بی‌صدا گم شد.
  // قرارداد جدید: اول persist، بعد تلاش ارسال؛ شکست گذرا پیام را در صف نگه می‌دارد.
  test('zombie send (transport fail) keeps message queued for retry', () async {
    var calls = 0;
    final res = await ChatService.postOrQueuePersisted(
      'public',
      _payload('zombie1'),
      sender: (ch, p) async {
        calls++;
        return const SendOutcome.transportFail();
      },
    );
    expect(res.status, PersistSendStatus.retryPending);
    expect(calls, 1);
    expect(await OutboxQueue.pendingCount(), 1);
    final stored = await _stored();
    expect(stored.single['cid'], 'zombie1');
    expect(stored.single['st'], 'queued');

    // retry با همان شناسه از مسیر flush تحویل می‌شود و رکورد تکراری نمی‌سازد
    await OutboxQueue.flush((ch, p) async => const SendOutcome.ok());
    expect(await OutboxQueue.pendingCount(), 0);
  });

  test('permanent server rejection stays in outbox as failed, no retry loop',
      () async {
    final res = await ChatService.postOrQueuePersisted(
      'public',
      _payload('perm1'),
      sender: (ch, p) async => const SendOutcome.permanentFail('not_mahram'),
    );
    expect(res.status, PersistSendStatus.permanentlyFailed);
    expect(res.errorCode, 'not_mahram');
    final stored = await _stored();
    expect(stored.single['st'], 'failed');
    expect(stored.single['lastError'], 'not_mahram');

    var flushCalls = 0;
    await OutboxQueue.flush((ch, p) async {
      flushCalls++;
      return const SendOutcome.ok();
    });
    expect(flushCalls, 0, reason: 'failed items must not be retried by flush');
    expect(await OutboxQueue.pendingCount(), 1);
  });

  test('confirmed send removes the persisted item exactly once', () async {
    final res = await ChatService.postOrQueuePersisted(
      'public',
      _payload('ok1'),
      sender: (ch, p) async {
        // در لحظهٔ تلاش ارسال، پیام باید از قبل روی دیسک صف باشد
        expect(await OutboxQueue.pendingCount(), 1);
        return const SendOutcome.ok();
      },
    );
    expect(res.confirmed, isTrue);
    expect(await OutboxQueue.pendingCount(), 0);
  });

  test('persist failure (full outbox) never attempts send', () async {
    for (var i = 0; i < OutboxQueue.maxItems; i++) {
      await OutboxQueue.enqueue('public', _payload('f$i'));
    }
    var calls = 0;
    final res = await ChatService.postOrQueuePersisted(
      'public',
      _payload('overflow-new'),
      sender: (ch, p) async {
        calls++;
        return const SendOutcome.ok();
      },
    );
    expect(res.status, PersistSendStatus.persistFailed);
    expect(calls, 0);
    expect(await OutboxQueue.pendingCount(), OutboxQueue.maxItems);
  });

  test('re-enqueue of same stable id (edit) replaces payload with fresh uid',
      () async {
    final uid1 = await OutboxQueue.enqueue('public', _payload('edit1', x: 'v1'));
    final uid2 = await OutboxQueue.enqueue('public', _payload('edit1', x: 'v2'));
    expect(uid1, isNotEmpty);
    expect(uid2, isNotEmpty);
    expect(uid2, isNot(uid1));
    expect(await OutboxQueue.pendingCount(), 1);
    final stored = await _stored();
    expect((stored.single['p'] as Map)['x'], 'v2');
    expect(stored.single['uid'], uid2);
  });

  test('payload without stable id is delivered directly, never queued',
      () async {
    final res = await ChatService.postOrQueuePersisted(
      'public',
      <String, dynamic>{'t': 1, 'x': 'no-id'},
      sender: (ch, p) async => const SendOutcome.ok(),
    );
    expect(res.confirmed, isTrue);
    expect(await OutboxQueue.pendingCount(), 0);
  });

  // ACK هر پیام فقط همان پیام را تعیین وضعیت می‌کند و فریم سوکت قدیمی
  // (نسل قبلی) نباید روی اتصال جدید اثر بگذارد.
  test('per-message ACK isolation + stale generation frames ignored', () async {
    final t = WsChatTransport.instance;
    final channels = <_CapChannel>[];
    final prev = t.wsConnector;
    t.wsConnector = (uri) {
      final ch = _CapChannel();
      channels.add(ch);
      return ch;
    };
    addTearDown(() {
      t.wsConnector = prev;
      t.dispose();
    });

    await t.ensureConnected('TESTUSER');
    expect(t.isConnected, isTrue);
    expect(channels.length, 1);

    Map<String, dynamic> msg(String id) =>
        <String, dynamic>{'k': id, 't': 1, 'x': 'hi'};

    Future<void> waitSent(_CapChannel ch, int n) async {
      for (var i = 0; i < 500 && ch.capSink.sent.length < n; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ch.capSink.sent.length, greaterThanOrEqualTo(n));
    }

    final fA = t.sendEncrypted('public', msg('A1'));
    final fB = t.sendEncrypted('public', msg('B1'));
    await waitSent(channels[0], 2);

    // ack فقط برای B
    channels[0].controller.add('{"op":"ack","id":"B1","t":1798460000000}');
    final outB = await fB.timeout(const Duration(seconds: 5));
    expect(outB.ok, isTrue);

    // خطای صریح فقط برای A؛ B قبلاً موفق شده و نباید تغییر کند
    channels[0].controller.add(
        '{"op":"error","id":"A1","code":"not_mahram","t":1798460000000}');
    final outA = await fA.timeout(const Duration(seconds: 5));
    expect(outA.ok, isFalse);
    expect(outA.permanent, isTrue);
    expect(outA.errorCode, 'not_mahram');

    // نسل جدید: سوکت قبلی خطا می‌دهد (drop) و reconnect می‌کنیم؛
    // کنترلر قدیمی باز می‌ماند تا فریم دیررس نسل قبل را شبیه‌سازی کنیم.
    channels[0].controller.addError(StateError('socket dropped'));
    await pumpEventQueue();
    await t.ensureConnected('TESTUSER');
    expect(channels.length, 2);
    expect(t.isConnected, isTrue);

    var dDone = false;
    SendOutcome? dOut;
    final fD = t.sendEncrypted('public', msg('D1'));
    fD.then((o) {
      dDone = true;
      dOut = o;
    });
    await waitSent(channels[1], 1);

    // ack روی سوکت قدیمی (نسل قبل) نباید D را کامل کند
    channels[0].controller.add('{"op":"ack","id":"D1","t":1798460000000}');
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(dDone, isFalse, reason: 'stale-socket frame must be ignored');

    // ack روی سوکت فعلی D را موفق می‌کند
    channels[1].controller.add('{"op":"ack","id":"D1","t":1798460000000}');
    await fD.timeout(const Duration(seconds: 5));
    expect(dDone, isTrue);
    expect(dOut?.ok, isTrue);
  });
}
