import 'dart:async';

import 'package:bagzadeh_baneh/chat_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _FakeSink implements WebSocketSink {
  @override
  Future add(dynamic data) => Future<void>.value();

  @override
  Future addStream(Stream<dynamic> stream) => Future<void>.value();

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future close([int? closeCode, String? closeReason]) => Future<void>.value();

  @override
  Future<void> get done => Future<void>.value();
}

class _FakeChannel with StreamChannelMixin<dynamic> implements WebSocketChannel {
  final StreamController<dynamic> _stream = StreamController<dynamic>();
  final _FakeSink _sink = _FakeSink();
  final Future<dynamic> _ready;

  _FakeChannel(this._ready);

  @override
  Stream<dynamic> get stream => _stream.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  Future<dynamic> get ready => _ready;

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('concurrent ensureConnected opens exactly one socket', () async {
    SharedPreferences.setMockInitialValues({
      'api_host_chosen_v1': 'shajare.payeshschool.ir',
    });
    final t = WsChatTransport.instance;
    var connects = 0;
    final prev = t.wsConnector;
    t.wsConnector = (uri) {
      connects++;
      // ready دیرتر از فراخوانی دوم می‌رسد؛ بدون mutex دومی سوکت دوم می‌ساخت
      return _FakeChannel(
          Future<void>.delayed(const Duration(milliseconds: 150)));
    };
    addTearDown(() {
      t.wsConnector = prev;
      t.dispose();
    });

    final f1 = t.ensureConnected('TESTUSER');
    final f2 = t.ensureConnected('TESTUSER');
    await Future.wait([f1, f2]);

    expect(connects, 1);
    expect(t.isConnected, isTrue);
  });
}
