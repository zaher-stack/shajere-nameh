import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'net_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat_transport.dart';
import 'jalali.dart';
import 'i18n.dart';

/// ساعت مرجع سرور (منطقهٔ زمانی رسمی ایران / تهران UTC+03:30).
/// باعث می‌شود همهٔ کاربران بدون توجه به ساعت یا منطقهٔ زمانی گوشی،
/// یک تاریخ و ساعت کاملاً یکسان در چت، حضور، اعلان‌ها و صندوق‌ها ببینند.
class ServerClock {
  ServerClock._();

  static const int tehranOffsetMs = 210 * 60 * 1000; // +03:30
  static const String _kOffsetPref = 'srv_clock_offset_ms';

  static int _offsetMs = 0; // serverUtcMs - localUtcMs
  static bool _synced = false;
  static Timer? _timer;

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static bool get synced => _synced;
  static int get offsetMs => _offsetMs;

  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _offsetMs = prefs.getInt(_kOffsetPref) ?? 0;
    } catch (_) {}
    unawaited(syncNow());
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => syncNow());
  }

  /// تنظیم مستقیم از روی فریم‌های WebSocket (pong / ack / msg)
  static void applyServerMs(int serverUtcMs) {
    if (serverUtcMs < 1700000000000) return;
    final localMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final nextOffset = serverUtcMs - localMs;
    if ((nextOffset - _offsetMs).abs() > 1500 || !_synced) {
      _offsetMs = nextOffset;
      _synced = true;
      revision.value++;
      SharedPreferences.getInstance()
          .then((p) => p.setInt(_kOffsetPref, _offsetMs))
          .catchError((_) => false);
    }
  }

  static Future<bool> syncNow() async {
    final base = ChatBackendConfig.resolvedApiBase();
    if (base == null || base.isEmpty) return false;
    final clean = base.endsWith('/api') ? base : '$base/api';
    try {
      final t0 = DateTime.now().toUtc().millisecondsSinceEpoch;
      final res = await Net.client.get(Uri.parse('$clean/time'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return false;
      final t1 = DateTime.now().toUtc().millisecondsSinceEpoch;
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final srv = ((j['utc_ms'] ?? j['now']) as num?)?.toInt() ?? 0;
      if (srv < 1700000000000) return false;
      final rttHalf = (t1 - t0) ~/ 2;
      applyServerMs(srv + rttHalf);
      return true;
    } catch (_) {
      return false;
    }
  }

  static int nowMs() => DateTime.now().toUtc().millisecondsSinceEpoch + _offsetMs;

  static DateTime nowUtc() =>
      DateTime.fromMillisecondsSinceEpoch(nowMs(), isUtc: true);

  /// زمان تهران (+03:30) به شکل DateTime با فیلدهای year/month/day/hour/minute تهران
  static DateTime tehranDateTime([int? epochMs]) {
    final ms = epochMs ?? nowMs();
    return DateTime.fromMillisecondsSinceEpoch(ms + tehranOffsetMs, isUtc: true);
  }

  static Jalali jalaliNow() {
    final t = tehranDateTime();
    return Jalali.fromGregorian(t.year, t.month, t.day);
  }

  static Jalali jalaliFromMs(int epochMs) {
    final t = tehranDateTime(epochMs);
    return Jalali.fromGregorian(t.year, t.month, t.day);
  }

  static String faDigits(String s) => localizeDigits(s);

  static String _two(int n) => n < 10 ? '0$n' : '$n';

  static String faTime(int epochMs) {
    final t = tehranDateTime(epochMs);
    return faDigits('${_two(t.hour)}:${_two(t.minute)}');
  }

  static String faDate(int epochMs) {
    if (currentCalendar == AppCalendar.gregorian) {
      final t = tehranDateTime(epochMs);
      return faDigits('${t.year}/${_two(t.month)}/${_two(t.day)}');
    }
    final j = jalaliFromMs(epochMs);
    return faDigits(j.format());
  }

  static String faDateTime(int epochMs) => '${faDate(epochMs)} · ${faTime(epochMs)}';
}
