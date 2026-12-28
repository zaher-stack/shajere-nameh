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
