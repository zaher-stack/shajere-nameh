import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
import 'funds.dart';

/// تنظیمات امنیتی و حریم خصوصی — مدیر در پنل تغییر می‌دهد و با انتشار از
/// طریق ntfy به‌صورت خودکار روی همهٔ دستگاه‌ها اعمال می‌شود؛
/// دیگر لازم نیست برای تغییر محدودیت‌ها کد عوض شود.
class SecuritySettings {
  /// 'women' = محدودیت فقط برای پروفایل/اطلاعات خانم‌ها (پیش‌فرض جدید)
  /// 'all'  = محدودیت برای همه (رفتار کلاسیک قبلی)
  String mode = 'women';

  /// درجهٔ خویشاوندی مجاز برای دیدن جزئیات (۰ = بدون محدودیت)
  int degree = 4;

  /// شماره تلفن و نشانی فقط تا درجهٔ مشخص نمایش داده شود
  bool contactLimitOn = true;
  int contactDegree = 4;

  /// زمان آخرین پیام منتشرشده/دریافتی (برای نمایش وضعیت همگام‌سازی)
  int t = 0;

  static SecuritySettings I = SecuritySettings();

  /// سقف اعمال‌شدهٔ درجه (۰ یا منفی = بدون محدودیت)
  int get degreeLimit => degree <= 0 ? 999 : degree;
  int get contactLimit =>
      contactLimitOn ? (contactDegree <= 0 ? 999 : contactDegree) : 999;

  Map<String, dynamic> toJson() => {
        'id': 'security',
        'ty': 'sec',
        'mode': mode,
        'degree': degree,
        'clo': contactLimitOn,
        'cd': contactDegree,
        't': DateTime.now().millisecondsSinceEpoch,
      };

  void apply(Map<String, dynamic> j) {
    mode = '${j['mode'] ?? 'women'}' == 'all' ? 'all' : 'women';
    degree = ((j['degree'] ?? 4) as num).toInt();
    contactLimitOn = j['clo'] != false;
    contactDegree = ((j['cd'] ?? 4) as num).toInt();
    t = ((j['t'] ?? 0) as num).toInt();
  }

  static const _prefsKey = 'security_settings';

  /// بارگذاری: اول کش محلی، سپس تازه‌ترین نسخهٔ منتشرشده از سرور
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final local = prefs.getString(_prefsKey);
      if (local != null && local.isNotEmpty) {
        I.apply(jsonDecode(local) as Map<String, dynamic>);
      }
    } catch (_) {}
    try {
      final list =
          await ChatService.syncLatest('security', 'sec_cache', 'id');
      Map<String, dynamic>? best;
      for (final m in list) {
        if ('${m['id']}' != 'security') continue;
        if (best == null ||
            ((m['t'] ?? 0) as num) >= ((best['t'] ?? 0) as num)) {
          best = m;
        }
      }
      if (best != null && ((best['t'] ?? 0) as num) >= I.t) {
        I.apply(best);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefsKey, jsonEncode(best));
      }
    } catch (_) {}
  }

  /// انتشار تغییرات به همهٔ دستگاه‌ها
  static Future<bool> publish() async {
    final j = I.toJson();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(j));
    } catch (_) {}
    return ChatService.post('security', j);
  }

  static String get statusText {
    if (I.t == 0) return 'هنوز منتشر نشده است';
    final d = DateTime.fromMillisecondsSinceEpoch(I.t);
    String two(int n) => n < 10 ? '0$n' : '$n';
    return 'آخرین انتشار: ${two(d.hour)}:${two(d.minute)} — '
        '${FundRegistry.faJalaliDate(d)}';
  }
}
