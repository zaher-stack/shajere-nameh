import 'dart:convert';
import 'i18n.dart';
import 'net_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
import 'chat_transport.dart';
import 'funds.dart';

/// تنظیمات امنیتی و حریم خصوصی — مدیر در پنل تغییر می‌دهد و هم روی سرور
/// (`/api/admin/security-policy`) و هم روی همهٔ دستگاه‌ها اعمال می‌شود.
class SecuritySettings {
  /// 'women' = محدودیت فقط برای پروفایل/اطلاعات بانوان زنده نسل جدید
  /// 'all'  = محدودیت برای همه (رفتار کلاسیک قبلی)
  String mode = 'women';

  /// درجهٔ خویشاوندی مجاز برای دیدن جزئیات (۰ = بدون محدودیت)
  /// پیش‌فرض: ۴ گام گراف = تا پسرعمو/دخترعمو (درجه ۳ عرفی)
  int degree = 4;

  /// حداقل نسل بانوان زنده برای اعمال محدودیت (پیش‌فرض: نسل ۱۲ و ۱۳ به بالا)
  int womenMinGen = 12;

  /// مخفی‌سازی کامل بانوان محافظت‌شده برای افراد فراتر از درجه مجاز
  /// (عدم نمایش حتی با عنوان «بانوی خانواده» و مسدودسازی بازکردن پروفایل)
  bool hideProtectedWomen = true;

  /// شماره تلفن و نشانی فقط تا درجهٔ مشخص نمایش داده شود
  bool contactLimitOn = true;
  int contactDegree = 4;

  /// قانون گفتگوی مستقیم (DM) بانوان:
  /// 'mahram'  = فقط محارم (پدر، مادر، برادر، خواهر، عمو، عمه، دایی، خاله، همسر، فرزند، نوه، جد)
  /// 'cousins' = تا پسرعمو/دخترعمو
  /// 'open'    = آزاد
  String chatWomanRule = 'mahram';

  /// اجازه گفتگوی آزاد بین بانوان (زن ↔ زن)
  bool chatFemaleSameSexOpen = true;

  /// محدودیت صدور کد دعوت: فقط تا درجهٔ مشخص اطراف خود صادرکننده
  bool inviteLimitOn = true;
  int inviteDegree = 4; // خانواده + عمو/عمه/دایی/خاله + پسرعمو/دخترعمو

  /// زمان آخرین انتشار/دریافت
  int t = 0;

  static SecuritySettings I = SecuritySettings();

  int get degreeLimit => degree <= 0 ? 999 : degree;
  int get contactLimit =>
      contactLimitOn ? (contactDegree <= 0 ? 999 : contactDegree) : 999;
  int get inviteLimit =>
      inviteLimitOn ? (inviteDegree <= 0 ? 999 : inviteDegree) : 999;

  Map<String, dynamic> toJson() => {
        'id': 'security',
        'ty': 'sec',
        'mode': mode,
        'degree': degree,
        'wmg': womenMinGen,
        'hpw': hideProtectedWomen,
        'clo': contactLimitOn,
        'cd': contactDegree,
        'cwr': chatWomanRule,
        'cfs': chatFemaleSameSexOpen,
        'ilo': inviteLimitOn,
        'idg': inviteDegree,
        't': DateTime.now().millisecondsSinceEpoch,
      };

  Map<String, dynamic> toServerPolicy() => {
        'mode': mode,
        'degree': degree,
        'womenMinGen': womenMinGen,
        'hideProtectedWomen': hideProtectedWomen,
        'contactLimitOn': contactLimitOn,
        'contactDegree': contactDegree,
        'chatWomanRule': chatWomanRule,
        'chatFemaleSameSexOpen': chatFemaleSameSexOpen,
        'inviteLimitOn': inviteLimitOn,
        'inviteDegree': inviteDegree,
      };

  void apply(Map<String, dynamic> j) {
    mode = '${j['mode'] ?? mode}' == 'all' ? 'all' : 'women';
    if (j['degree'] is num) degree = (j['degree'] as num).toInt();
    if (j['wmg'] is num) womenMinGen = (j['wmg'] as num).toInt();
    if (j['womenMinGen'] is num) womenMinGen = (j['womenMinGen'] as num).toInt();
    if (j['hpw'] != null) hideProtectedWomen = j['hpw'] != false;
    if (j['hideProtectedWomen'] != null) {
      hideProtectedWomen = j['hideProtectedWomen'] != false;
    }
    if (j['clo'] != null) contactLimitOn = j['clo'] != false;
    if (j['contactLimitOn'] != null) {
      contactLimitOn = j['contactLimitOn'] != false;
    }
    if (j['cd'] is num) contactDegree = (j['cd'] as num).toInt();
    if (j['contactDegree'] is num) {
      contactDegree = (j['contactDegree'] as num).toInt();
    }
    final cr = '${j['cwr'] ?? j['chatWomanRule'] ?? chatWomanRule}';
    if (cr == 'mahram' || cr == 'cousins' || cr == 'open') {
      chatWomanRule = cr;
    }
    if (j['cfs'] != null) chatFemaleSameSexOpen = j['cfs'] != false;
    if (j['chatFemaleSameSexOpen'] != null) {
      chatFemaleSameSexOpen = j['chatFemaleSameSexOpen'] != false;
    }
    if (j['ilo'] != null) inviteLimitOn = j['ilo'] != false;
    if (j['inviteLimitOn'] != null) {
      inviteLimitOn = j['inviteLimitOn'] != false;
    }
    if (j['idg'] is num) inviteDegree = (j['idg'] as num).toInt();
    if (j['inviteDegree'] is num) {
      inviteDegree = (j['inviteDegree'] as num).toInt();
    }
    final ts = j['t'] ?? j['updatedMs'];
    if (ts is num) t = ts.toInt();
  }

  static const _prefsKey = 'security_settings';

  /// بارگذاری: اول کش محلی، سپس سیاست زندهٔ سرور، سپس کانال `security`
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final local = prefs.getString(_prefsKey);
      if (local != null && local.isNotEmpty) {
        I.apply(jsonDecode(local) as Map<String, dynamic>);
      }
    } catch (_) {}
    // سیاست مستقیم از سرور (سریع‌تر و همیشه تازه)
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase != null) {
        final resp = await Net.client.get(Uri.parse('$apiBase/security-policy'))
            .timeout(const Duration(seconds: 6));
        if (resp.statusCode == 200) {
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          final pol = j['policy'];
          if (pol is Map) {
            final pm = Map<String, dynamic>.from(pol);
            final pts = (pm['updatedMs'] is num) ? (pm['updatedMs'] as num).toInt() : 0;
            if (pts >= I.t) {
              I.apply(pm);
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString(_prefsKey, jsonEncode(I.toJson()));
            }
          }
        }
      }
    } catch (_) {}
    try {
      final list = await ChatService.syncLatest('security', 'sec_cache', 'id');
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

  /// انتشار تغییرات هم روی سرور (اجرای قطعی محرمیت) و هم روی همهٔ دستگاه‌ها
  static Future<bool> publish({String? adminToken}) async {
    final j = I.toJson();
    I.t = (j['t'] as num).toInt();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(j));
    } catch (_) {}
    var serverOk = false;
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase != null) {
        final prefs = await SharedPreferences.getInstance();
        final tok = (adminToken ?? prefs.getString('admin_email_token') ?? '').trim();
        final resp = await Net.client.post(
              Uri.parse('$apiBase/admin/security-policy'),
              headers: {
                'Content-Type': 'application/json',
                if (tok.isNotEmpty) 'x-admin-token': tok,
              },
              body: jsonEncode({...I.toServerPolicy(), if (tok.isNotEmpty) 'token': tok}),
            )
            .timeout(const Duration(seconds: 10));
        serverOk = resp.statusCode == 200;
      }
    } catch (_) {}
    final chOk = await ChatService.post('security', j);
    return serverOk || chOk;
  }

  static String get statusText {
    if (I.t == 0) return tr('پیش‌فرض امن فعال است');
    final d = DateTime.fromMillisecondsSinceEpoch(I.t);
    String two(int n) => n < 10 ? '0$n' : '$n';
    return trf('آخرین انتشار: {0}:{1} — {2}',
        [two(d.hour), two(d.minute), FundRegistry.faJalaliDate(d)]);
  }
}
