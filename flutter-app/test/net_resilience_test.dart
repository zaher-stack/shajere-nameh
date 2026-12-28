import 'dart:async';
import 'dart:math';

import 'package:bagzadeh_baneh/net_resilience.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pickProbeWinner', () {
    const order = ['a.example', 'b.example', 'c.example'];

    test('fastest healthy host wins', () {
      expect(
        pickProbeWinner({'a.example': 900, 'b.example': 200, 'c.example': 700}, order),
        'b.example',
      );
    });

    test('within 250ms the earlier host in preference order wins', () {
      expect(
        pickProbeWinner({'a.example': 400, 'b.example': 200}, order),
        'a.example',
      );
      expect(
        pickProbeWinner({'a.example': 451, 'b.example': 200}, order),
        'b.example',
      );
    });

    test('only later host healthy', () {
      expect(pickProbeWinner({'c.example': 300}, order), 'c.example');
    });

    test('no healthy host -> null', () {
      expect(pickProbeWinner(const {}, order), isNull);
    });
  });


  group('raceProbeWinner', () {
    const order = ['a.example', 'b.example', 'c.example'];

    test('only one host answers -> it wins without waiting for stragglers',
        () async {
      final winner = await raceProbeWinner(order, (host) async {
        if (host == 'c.example') {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return 180;
        }
        return Completer<int?>().future; // هرگز جواب نمی‌دهند
      }).timeout(const Duration(seconds: 2));
      expect(winner, 'c.example');
    });

    test('fast failure does not beat a slower success', () async {
      final winner = await raceProbeWinner(order, (host) async {
        switch (host) {
          case 'a.example':
            return null; // قطع فوری
          case 'b.example':
            await Future<void>.delayed(const Duration(milliseconds: 60));
            return 300;
          default:
            return Completer<int?>().future;
        }
      }).timeout(const Duration(seconds: 2));
      expect(winner, 'b.example');
    });

    test('all hosts fail -> null', () async {
      final winner = await raceProbeWinner(order, (host) async => null);
      expect(winner, isNull);
    });

    test('near-simultaneous answers keep preference order (250ms rule)',
        () async {
      final winner = await raceProbeWinner(order, (host) async {
        switch (host) {
          case 'a.example':
            await Future<void>.delayed(const Duration(milliseconds: 40));
            return 400;
          case 'b.example':
            return 200; // فقط ۲۰۰ms سریع‌تر
          default:
            return null;
        }
      }).timeout(const Duration(seconds: 2));
      expect(winner, 'a.example');
    });
  });

  group('reconnectBackoff', () {
    test('exponential base with bounded jitter and 20s cap', () {
      final r = Random(7);
      int ms(int attempt) => reconnectBackoff(attempt, random: r).inMilliseconds;
      expect(ms(0), inInclusiveRange(2000, 2999));
      expect(ms(1), inInclusiveRange(4000, 4999));
      expect(ms(2), inInclusiveRange(8000, 8999));
      expect(ms(3), inInclusiveRange(16000, 16999));
      expect(ms(4), inInclusiveRange(20000, 20999));
      expect(ms(5), inInclusiveRange(20000, 20999));
      expect(ms(12), inInclusiveRange(20000, 20999));
    });

    test('negative attempt behaves like first attempt', () {
      final r = Random(3);
      final v = reconnectBackoff(-4, random: r).inMilliseconds;
      expect(v, inInclusiveRange(2000, 2999));
    });
  });

  group('decideConnRecovery', () {
    ConnRecovery decide({
      bool connected = false,
      bool connecting = false,
      bool reconnectPending = false,
      bool hasUser = true,
      int lastSeenMs = 0,
      int nowMs = 100000,
    }) =>
        decideConnRecovery(
          connected: connected,
          connecting: connecting,
          reconnectPending: reconnectPending,
          hasUser: hasUser,
          lastSeenMs: lastSeenMs,
          nowMs: nowMs,
        );

    test('stale connected socket is declared dead', () {
      expect(decide(connected: true, lastSeenMs: 80000),
          ConnRecovery.deadSocket);
    });

    test('fresh connected socket is left alone', () {
      expect(decide(connected: true, lastSeenMs: 95000), ConnRecovery.none);
      expect(decide(connected: true, lastSeenMs: 0), ConnRecovery.none);
    });

    test('idle disconnected with user starts connecting', () {
      expect(decide(), ConnRecovery.ensureConnected);
    });

    test('connecting or reconnect-pending stays hands-off', () {
      expect(decide(connecting: true), ConnRecovery.none);
      expect(decide(reconnectPending: true), ConnRecovery.none);
    });

    test('no user yet -> nothing to connect', () {
      expect(decide(hasUser: false), ConnRecovery.none);
    });
  });
}
