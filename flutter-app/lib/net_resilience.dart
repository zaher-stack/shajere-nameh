import 'dart:async';
import 'dart:math';

/// انتخاب میزبان از نتایج پروب موازی `(host -> latencyMs)`:
///
/// سریع‌ترین میزبان سالم برنده است، ولی میزبان مقدم‌تر در
/// [preferenceOrder] اگر حداکثر ۲۵۰ms از سریع‌ترین عقب باشد همان
/// انتخاب می‌شود؛ این‌طور بین دو میزبان تقریباً هم‌سرعت نوسان انتخاب
/// رخ نمی‌دهد و ترتیب فریز کاندیدها همچنان معیار ترجیح است.
/// اگر هیچ میزبانی سالم نباشد `null` برمی‌گردد.
String? pickProbeWinner(
  Map<String, int> latencyByHost,
  List<String> preferenceOrder,
) {
  int? minMs;
  for (final ms in latencyByHost.values) {
    if (minMs == null || ms < minMs) minMs = ms;
  }
  if (minMs == null) return null;
  for (final host in preferenceOrder) {
    final ms = latencyByHost[host];
    if (ms != null && ms <= minMs + 250) return host;
  }
  return null;
}

/// مسابقهٔ پروب: پروب همهٔ میزبان‌ها هم‌زمان اجرا می‌شود و **اولین موفقیت**
/// (حتی اگر بقیه هنوز در راه‌اند یا هنگ کرده‌اند) برنده است؛ برای کندترین
/// میزبان صبر نمی‌کنیم. بعد از اولین موفقیت فقط یک پنجرهٔ کوتاه [grace]
/// منتظر پاسخ‌های تقریباً هم‌زمان می‌مانیم تا [pickProbeWinner] با همان
/// قاعدهٔ قبلی (ترجیح میزبان مقدم‌تر در سقف ۲۵۰ms) تصمیم بگیرد و انتخاب
/// بین میزبان‌های هم‌سرعت نوسان نکند. اگر همه نال/خطا بدهند `null`.
///
/// چرا نه `Future.any` خام؟ چون any اولین *تکمیل‌شده* را برمی‌گرداند و
/// نالِ سریعِ یک میزبان قطع‌شده (connection refused فوری) قبل از پاسخ
/// میزبان سالمِ کندتر race را می‌برد و کل پروب بی‌نتیجه می‌شد.
Future<String?> raceProbeWinner(
  List<String> preferenceOrder,
  Future<int?> Function(String host) probe, {
  Duration grace = const Duration(milliseconds: 250),
}) async {
  if (preferenceOrder.isEmpty) return null;
  final successes = <String, int>{};
  final completer = Completer<String?>();
  Timer? graceTimer;
  var pending = preferenceOrder.length;

  void finish() {
    if (completer.isCompleted) return;
    graceTimer?.cancel();
    completer.complete(pickProbeWinner(successes, preferenceOrder));
  }

  void onDone(String host, int? ms) {
    if (completer.isCompleted) return;
    pending--;
    if (ms != null) {
      successes[host] = ms;
      if (pending == 0) {
        finish();
        return;
      }
      graceTimer ??= Timer(grace, finish);
    } else if (pending == 0) {
      finish();
    }
  }

  Future<void> runOne(String host) async {
    int? ms;
    try {
      ms = await probe(host);
    } catch (_) {
      ms = null;
    }
    onDone(host, ms);
  }

  for (final host in preferenceOrder) {
    unawaited(runOne(host));
  }
  return completer.future;
}

/// تأخیر تلاش مجدد WebSocket: بک‌آف نمایی ۲، ۴، ۸، ۱۶ و سقف
/// ۲۰ ثانیه، به‌علاوهٔ jitter تصادفی تا ۱ ثانیه (جلوگیری از تلاش
/// هم‌زمان همهٔ کلاینت‌ها بعد از قطعی سراسری). سقف ۶۰ ثانیه قبلی بعد از
/// تعویض VPN کاربر را تا یک دقیقه در حالت «قطع» نگه می‌داشت.
Duration reconnectBackoff(int attempt, {Random? random}) {
  final a = attempt < 0 ? 0 : attempt;
  final baseSec = min(20, 2 << min(a, 4));
  final jitterMs = (random ?? Random()).nextInt(1000);
  return Duration(milliseconds: baseSec * 1000 + jitterMs);
}

/// اقدام بازیابی لازم هنگام تغییر شبکه/رابط (Wi-Fi↔موبایل، VPN بالا/پایین).
enum ConnRecovery { none, deadSocket, ensureConnected }

/// تصمیم خالص برای هوک تغییر شبکه:
/// - سوکت «زنده‌نما» (وصل است ولی بیش از ۱۰ ثانیه فریمی نیامده) روی مسیر تازه
///   مرده است → قطع و بازیابی از مسیر معمول (پروب/میزبان بعدی).
/// - قطعِ بیکار (نه تلاش جاری، نه تایمر بازیابی) با کاربر معلوم → وصل را شروع کن.
/// - در غیر این صورت دست نزن (جلوگیری از قطعِ بی‌مورد هنگام جابه‌جایی سالم شبکه).
ConnRecovery decideConnRecovery({
  required bool connected,
  required bool connecting,
  required bool reconnectPending,
  required bool hasUser,
  required int lastSeenMs,
  required int nowMs,
}) {
  if (connected) {
    if (lastSeenMs > 0 && nowMs - lastSeenMs > 10000) {
      return ConnRecovery.deadSocket;
    }
    return ConnRecovery.none;
  }
  if (!connecting && !reconnectPending && hasUser) {
    return ConnRecovery.ensureConnected;
  }
  return ConnRecovery.none;
}

/// رکورد سلامت یک میزبان بر اساس نتایج واقعی پروب‌ها (موفقیت/شکست و RTT اخیر).
class HostHealth {
  int consecutiveFailures = 0;
  int lastSuccessMs = 0;
  int lastFailureMs = 0;
  int lastLatencyMs = -1;

  void recordSuccess(int latencyMs, int nowMs) {
    consecutiveFailures = 0;
    lastSuccessMs = nowMs;
    lastLatencyMs = latencyMs;
  }

  void recordFailure(int nowMs) {
    consecutiveFailures++;
    lastFailureMs = nowMs;
  }

  /// میزبان پس از ۳ شکست متوالی به مدت ۶۰ ثانیه از پروب کنار گذاشته می‌شود
  /// (بازگشت خودکار بعد از دورهٔ استراحت، بدون قفل دائمی).
  bool inCooldown(int nowMs) =>
      consecutiveFailures >= 3 && nowMs - lastFailureMs < 60000;
}

/// ردیابی سلامت همهٔ میزبان‌ها در یک جا (حافظه‌ای؛ با راه‌اندازی تازه صفر می‌شود).
class HostHealthTracker {
  final Map<String, HostHealth> _byHost = <String, HostHealth>{};

  HostHealth of(String host) => _byHost.putIfAbsent(host, () => HostHealth());

  void recordSuccess(String host, int latencyMs, int nowMs) =>
      of(host).recordSuccess(latencyMs, nowMs);

  void recordFailure(String host, int nowMs) => of(host).recordFailure(nowMs);

  bool inCooldown(String host, int nowMs) => of(host).inCooldown(nowMs);
}

/// ترتیب پروب: ترتیب ترجیح داده‌شده حفظ می‌شود (میزبان فعلیِ سالم مقدم است)
/// و فقط میزبان‌های وارد دورهٔ استراحت حذف می‌شوند. اگر همه در استراحت
/// باشند ترتیب دست‌نخورده برمی‌گردد — پروب‌نشدن بدتر از تلاش‌کردن است.
List<String> orderHostsForProbe(
  List<String> preferredOrder,
  HostHealthTracker health,
  int nowMs,
) {
  final usable =
      preferredOrder.where((h) => !health.inCooldown(h, nowMs)).toList();
  return usable.isEmpty ? List<String>.from(preferredOrder) : usable;
}

/// فاز مشتق‌شدهٔ اتصال برای UI و مانیتورینگ. «فقط سوکت باز» با «عملیات
/// موفق» قاطی نمی‌شود: صف ارسالِ پر یعنی syncing و سکوت طولانی روی
/// سوکتِ باز یعنی degraded.
enum ConnPhase { offline, connecting, reconnecting, online, degraded, syncing }

ConnPhase deriveConnPhase({
  required bool connected,
  required bool connecting,
  required bool reconnectPending,
  required int lastSeenMs,
  required int nowMs,
  required int pendingOutbox,
}) {
  if (!connected) {
    if (connecting) return ConnPhase.connecting;
    if (reconnectPending) return ConnPhase.reconnecting;
    return ConnPhase.offline;
  }
  if (pendingOutbox > 0) return ConnPhase.syncing;
  if (lastSeenMs > 0 && nowMs - lastSeenMs > 15000) return ConnPhase.degraded;
  return ConnPhase.online;
}
