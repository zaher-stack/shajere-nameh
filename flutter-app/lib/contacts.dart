import 'chat.dart';

/// شماره/آدرس تماس ثبت‌شده توسط خود اعضا.
///
/// هر کاربر می‌تواند شمارهٔ خودش را روی پروفایلش وارد کند؛ در جریان
/// «contacts» ذخیره می‌شود و روی همهٔ دستگاه‌ها می‌آید. دیدن شمارهٔ
/// دیگران همچنان تابع قواعد حریم خصوصیِ صفحهٔ پروفایل است.
class ContactBook {
  static Map<String, String> mob = {};
  static Map<String, String> addr = {};

  static String mobOf(String pid, String fallback) {
    final v = mob[pid];
    return (v != null && v.isNotEmpty) ? v : fallback;
  }

  static String addrOf(String pid, String fallback) {
    final v = addr[pid];
    return (v != null && v.isNotEmpty) ? v : fallback;
  }

  static Future<void> load() async {
    try {
      final rows =
          await ChatService.syncLatest('contacts', 'contacts_cache', 'id');
      for (final r in rows) {
        if ('${r['ty'] ?? ''}' != 'contact') continue;
        final p = '${r['p'] ?? ''}';
        if (p.isEmpty) continue;
        final m = '${r['mob'] ?? ''}';
        final a = '${r['addr'] ?? ''}';
        if (m.isNotEmpty) mob[p] = m;
        if (a.isNotEmpty) addr[p] = a;
      }
    } catch (_) {
      // بدون شبکه: همان مقادیر محلی قبلی می‌مانند
    }
  }

  /// ثبت/ویرایش تماس خودِ کاربر (آخرین نوشته برنده است).
  static Future<bool> save(String pid, {String? mobile, String? address}) async {
    final payload = <String, dynamic>{
      'ty': 'contact',
      'id': 'c-$pid', // یک ردیف برای هر نفر → آخرین ویرایش جای قبلی را می‌گیرد
      'p': pid,
      't': DateTime.now().millisecondsSinceEpoch,
      'mob': mobile ?? mob[pid] ?? '',
      'addr': address ?? addr[pid] ?? '',
    };
    final ok = await ChatService.post('contacts', payload);
    if (ok) {
      final m = '${payload['mob']}';
      final a = '${payload['addr']}';
      if (m.isNotEmpty) {
        mob[pid] = m;
      } else {
        mob.remove(pid);
      }
      if (a.isNotEmpty) {
        addr[pid] = a;
      } else {
        addr.remove(pid);
      }
    }
    return ok;
  }
}
