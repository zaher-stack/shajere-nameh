import 'package:bagzadeh_baneh/net_resilience.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HostHealth cooldown', () {
    test('success resets consecutive failures', () {
      final h = HostHealth();
      h.recordFailure(1000);
      h.recordFailure(1100);
      expect(h.consecutiveFailures, 2);
      h.recordSuccess(42, 1200);
      expect(h.consecutiveFailures, 0);
      expect(h.lastLatencyMs, 42);
      expect(h.inCooldown(1200), isFalse);
    });

    test('3 failures trigger 60s cooldown then auto-recover', () {
      final h = HostHealth();
      final t0 = 100000;
      h.recordFailure(t0);
      h.recordFailure(t0 + 100);
      expect(h.inCooldown(t0 + 200), isFalse);
      h.recordFailure(t0 + 200);
      expect(h.inCooldown(t0 + 200), isTrue);
      expect(h.inCooldown(t0 + 200 + 59000), isTrue);
      expect(h.inCooldown(t0 + 200 + 61000), isFalse);
    });

    test('success clears cooldown immediately', () {
      final h = HostHealth();
      for (var i = 0; i < 3; i++) {
        h.recordFailure(5000 + i);
      }
      expect(h.inCooldown(5010), isTrue);
      h.recordSuccess(10, 5020);
      expect(h.inCooldown(5020), isFalse);
    });
  });

  group('orderHostsForProbe', () {
    test('drops cooling hosts, keeps preference order', () {
      final tracker = HostHealthTracker();
      for (var i = 0; i < 3; i++) {
        tracker.recordFailure('b', 1000 + i);
      }
      final order = orderHostsForProbe(['a', 'b', 'c'], tracker, 2000);
      expect(order, ['a', 'c']);
    });

    test('all cooling falls back to full order', () {
      final tracker = HostHealthTracker();
      for (final host in ['a', 'b']) {
        for (var i = 0; i < 3; i++) {
          tracker.recordFailure(host, 1000 + i);
        }
      }
      expect(orderHostsForProbe(['a', 'b'], tracker, 2000), ['a', 'b']);
    });

    test('incumbent stays first when healthy', () {
      final tracker = HostHealthTracker();
      tracker.recordSuccess('mirror', 80, 1000);
      expect(orderHostsForProbe(['mirror', 'main'], tracker, 2000),
          ['mirror', 'main']);
    });
  });

  group('deriveConnPhase', () {
    ConnPhase derive({
      bool connected = false,
      bool connecting = false,
      bool reconnectPending = false,
      int lastSeenMs = 0,
      int nowMs = 100000,
      int pendingOutbox = 0,
    }) =>
        deriveConnPhase(
          connected: connected,
          connecting: connecting,
          reconnectPending: reconnectPending,
          lastSeenMs: lastSeenMs,
          nowMs: nowMs,
          pendingOutbox: pendingOutbox,
        );

    test('disconnected phases', () {
      expect(derive(), ConnPhase.offline);
      expect(derive(connecting: true), ConnPhase.connecting);
      expect(derive(reconnectPending: true), ConnPhase.reconnecting);
      expect(derive(connecting: true, reconnectPending: true),
          ConnPhase.connecting);
    });

    test('connected phases', () {
      expect(derive(connected: true, lastSeenMs: 99000), ConnPhase.online);
      expect(derive(connected: true, lastSeenMs: 80000), ConnPhase.degraded);
      expect(derive(connected: true, lastSeenMs: 99000, pendingOutbox: 2),
          ConnPhase.syncing);
      expect(derive(connected: true, lastSeenMs: 50000, pendingOutbox: 1),
          ConnPhase.syncing);
    });
  });
}
