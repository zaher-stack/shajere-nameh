import 'package:shared_preferences/shared_preferences.dart';
import 'invite_code.dart' show kInviteMaxAttempts;

/// Local rate limit for failed invitation-code submissions.
class InviteAttemptStatus {
  const InviteAttemptStatus({required this.attempts, this.lockRemaining});

  final int attempts;
  final Duration? lockRemaining;

  bool get isLocked => lockRemaining != null;

  int get attemptsRemaining =>
      attempts >= kInviteMaxAttempts ? 0 : kInviteMaxAttempts - attempts;
}

class InviteCodeAttemptLock {
  InviteCodeAttemptLock._();

  static const Duration lockDuration = Duration(minutes: 15);
  static const String _failureCountKey = 'invite_code_failed_attempts_v1';
  static const String _lockUntilKey = 'invite_code_lock_until_ms_v1';

  static Future<Duration?> remainingLock({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final lockUntilMs = prefs.getInt(_lockUntilKey);
    if (lockUntilMs == null) return null;

    final current = now ?? DateTime.now();
    final remaining =
        DateTime.fromMillisecondsSinceEpoch(lockUntilMs).difference(current);
    if (remaining > Duration.zero) return remaining;

    await prefs.remove(_lockUntilKey);
    await prefs.remove(_failureCountKey);
    return null;
  }

  static Future<InviteAttemptStatus> recordFailure({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final activeLock = await remainingLock(now: current);
    if (activeLock != null) {
      return InviteAttemptStatus(
        attempts: kInviteMaxAttempts,
        lockRemaining: activeLock,
      );
    }

    final prefs = await SharedPreferences.getInstance();
    final attempts = (prefs.getInt(_failureCountKey) ?? 0) + 1;
    if (attempts >= kInviteMaxAttempts) {
      await prefs.setInt(
        _lockUntilKey,
        current.add(lockDuration).millisecondsSinceEpoch,
      );
      await prefs.setInt(_failureCountKey, kInviteMaxAttempts);
      return const InviteAttemptStatus(
        attempts: kInviteMaxAttempts,
        lockRemaining: lockDuration,
      );
    }

    await prefs.setInt(_failureCountKey, attempts);
    return InviteAttemptStatus(attempts: attempts);
  }

  static Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_failureCountKey);
    await prefs.remove(_lockUntilKey);
  }
}
