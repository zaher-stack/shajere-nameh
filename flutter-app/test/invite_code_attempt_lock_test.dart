import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/invite_code_attempt_lock.dart';
import '../lib/invite_code.dart' show kInviteMaxAttempts;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('locks for fifteen minutes on the third failed attempt', () async {
    final now = DateTime.utc(2026, 12, 20, 12);

    final first = await InviteCodeAttemptLock.recordFailure(now: now);
    final second = await InviteCodeAttemptLock.recordFailure(now: now);
    final third = await InviteCodeAttemptLock.recordFailure(now: now);

    expect(first.attemptsRemaining, 2);
    expect(second.attemptsRemaining, 1);
    expect(third.isLocked, isTrue);
    expect(third.lockRemaining, InviteCodeAttemptLock.lockDuration);
    expect(
      await InviteCodeAttemptLock.remainingLock(
        now: now.add(const Duration(minutes: 14)),
      ),
      const Duration(minutes: 1),
    );
  });

  test('lock expires and a fresh attempt count starts', () async {
    final now = DateTime.utc(2026, 12, 20, 12);
    for (var i = 0; i < kInviteMaxAttempts; i++) {
      await InviteCodeAttemptLock.recordFailure(now: now);
    }

    expect(
      await InviteCodeAttemptLock.remainingLock(
        now: now.add(const Duration(minutes: 15)),
      ),
      isNull,
    );
    final fresh = await InviteCodeAttemptLock.recordFailure(
      now: now.add(const Duration(minutes: 16)),
    );
    expect(fresh.attemptsRemaining, 2);
    expect(fresh.isLocked, isFalse);
  });

  test('successful invitation clears failures and lock state', () async {
    final now = DateTime.utc(2026, 12, 20, 12);
    for (var i = 0; i < kInviteMaxAttempts; i++) {
      await InviteCodeAttemptLock.recordFailure(now: now);
    }

    await InviteCodeAttemptLock.reset();
    final next = await InviteCodeAttemptLock.recordFailure(
      now: now.add(const Duration(minutes: 1)),
    );
    expect(next.attemptsRemaining, 2);
    expect(next.isLocked, isFalse);
  });
}
