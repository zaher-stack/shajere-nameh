import 'package:flutter/foundation.dart' show kIsWeb;
import '../i18n.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../channels.dart';
import '../chat_transport.dart';
import '../funds.dart';
import '../payment_gateway.dart';
import 'channel_admin_screen.dart';
import 'channel_sheet.dart';
import 'chat_screen.dart';
import 'telegram_chat_widgets.dart';
import '../view_scope.dart';
import 'package:local_auth/local_auth.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../chat.dart';
import '../sessions.dart';
import '../notif.dart';
import '../session.dart';
import '../data.dart';
import '../sorani.dart';
import '../family_echo.dart';
import '../invite_sheet.dart';
import '../notify_admin.dart';
import '../person_report.dart' show reportPersonProblem;
import '../theme.dart';
import '../server_clock.dart';
import '../net_client.dart';
import '../updater.dart';
import '../search/advanced_search_field.dart';
import '../search/search_options.dart';
import 'admin_storage_screen.dart';
import 'admin_users_analytics.dart';
import '../presence_service.dart';
import 'person_screen.dart';
import 'security_screens.dart';
import '../security_settings.dart';
import 'dart:async';
import 'dart:convert';
import 'package:audioplayers/audioplayers.dart';


/// شمارندهٔ پیام‌های خوانده‌نشدهٔ صندوق مدیر — بین تب‌ها مشترک است
final ValueNotifier<int> adminUnread = ValueNotifier<int>(0);

class AdminPanelScreen extends StatefulWidget {
  /// true وقتی با Navigator.push به‌عنوان روت مستقل باز شده (درگاه ورود)؛
  /// false وقتی روی اورلی برنامه است (منوی «بیشتر»).
  final bool asRoute;
  const AdminPanelScreen({super.key, this.asRoute = false});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

const String kAdminAllowedEmail = 'reza.ahmadi.baneh@gmail.com';

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  bool gateOpen = false;
  bool checking = true;
  bool emailVerified = false;
  bool otpSent = false;
  bool showTokenPaste = false;
  bool googleEnabled = false;
  bool otpEnabled = false;
  bool passwordEnabled = true;
  bool showPass = false;
  bool busy = false;
  final emailCtrl = TextEditingController(text: kAdminAllowedEmail);
  final passCtrl = TextEditingController();
  final otpCtrl = TextEditingController();
  final tokenCtrl = TextEditingController();
  final gateCtrl = TextEditingController();
  String message = '';

  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  @override
  void dispose() {
    emailCtrl.dispose();
    passCtrl.dispose();
    otpCtrl.dispose();
    tokenCtrl.dispose();
    gateCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAuthConfig() async {
    await ChatBackendConfig.load();
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) return;
    try {
      final resp = await Net.client.get(Uri.parse('$apiBase/admin/auth/config'))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200 && mounted) {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        setState(() {
          googleEnabled = j['google_enabled'] == true;
          otpEnabled = j['otp_enabled'] == true;
          passwordEnabled = j['password_enabled'] != false;
        });
      }
    } catch (_) {}
  }

  Future<void> _verifyServerToken(String rawToken) async {
    final token = rawToken.trim();
    if (token.isEmpty) {
      setState(() => message = tr('کد نشست دریافتی از Google را وارد کنید.'));
      return;
    }
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      setState(() => message = tr('سرور احراز هویت در دسترس نیست.'));
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final resp = await Net.client.post(
            Uri.parse('$apiBase/admin/auth/verify-token'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'token': token}),
          )
          .timeout(const Duration(seconds: 12));
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 200 && j['ok'] == true) {
        await _grant(
          emailToken: token,
          expiresAt: (j['expires_at'] as num?)?.toInt(),
        );
      } else {
        setState(() => message = tr('کد نشست معتبر نیست یا منقضی شده است.'));
      }
    } catch (_) {
      setState(() => message = tr('خطا در بررسی کد نشست روی سرور.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _loginWithPassword() async {
    final pw = passCtrl.text;
    if (pw.isEmpty) {
      setState(() => message = tr('رمز عبور مدیریت را وارد کنید.'));
      return;
    }
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      setState(() => message = tr('سرور احراز هویت در دسترس نیست.'));
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final resp = await Net.client.post(
            Uri.parse('$apiBase/admin/auth/password-login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'password': pw}),
          )
          .timeout(const Duration(seconds: 12));
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 200 && j['ok'] == true && j['token'] is String) {
        passCtrl.clear();
        await _grant(
          emailToken: j['token'] as String,
          expiresAt: (j['expires_at'] as num?)?.toInt(),
        );
      } else if (resp.statusCode == 429) {
        final w = j['wait_s'] ?? 60;
        setState(() => message = trf('تعداد تلاش ناموفق زیاد بود. {0} ثانیه دیگر تلاش کنید.', [w]));
      } else if (resp.statusCode == 401) {
        setState(() => message = tr('رمز عبور مدیریت نادرست است.'));
      } else {
        setState(() => message = tr('ورود با رمز روی سرور فعال نیست.'));
      }
    } catch (_) {
      setState(() => message = tr('خطا در ارتباط با سرور احراز هویت.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _startGoogleLogin() async {
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      setState(() => message = tr('سرور احراز هویت در دسترس نیست.'));
      return;
    }
    if (!googleEnabled) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title:       Text(tr('تنظیم یک‌بارهٔ Google OAuth')),
          content:       SelectableText(
            tr('برای بازکردن صفحهٔ رسمی انتخاب ایمیل گوگل (و محدودکردن ورود فقط به reza.ahmadi.baneh@gmail.com)، ') +
            tr('متغیرهای GOOGLE_CLIENT_ID و GOOGLE_CLIENT_SECRET را در سرور ثبت کنید.\n\n') +
            'Redirect URI:\nhttps://85.133.145.228/api/admin/auth/google/callback\\n(backup domain: https://shajare.payeshschool.ir/api/admin/auth/google/callback)\n\n' +
            tr('در حال حاضر می‌توانید با «رمز مدیریت» وارد شوید و بعد از نخستین ورود، اثر انگشت فعال می‌شود.'),
            style: TextStyle(fontSize: 12.5, height: 1.7),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child:       Text(tr('متوجه شدم')),
            ),
          ],
        ),
      );
      return;
    }
    final plat = kIsWeb ? 'web' : 'app';
    final uri = Uri.parse('$apiBase/admin/auth/google/start?platform=$plat');
    final mode = kIsWeb
        ? LaunchMode.platformDefault
        : LaunchMode.inAppBrowserView;
    try {
      final ok = await launchUrl(uri, mode: mode);
      if (!ok) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      if (!kIsWeb && mounted) {
        setState(() {
          showTokenPaste = true;
          message =
              trf('پس از تأیید ایمیل {0} در صفحهٔ Google، کد نمایش‌داده‌شده را کپی و در کادر زیر وارد کنید.', [kAdminAllowedEmail]);
        });
      }
    } catch (_) {
      setState(() => message = tr('باز کردن صفحهٔ ورود Google ناموفق بود.'));
    }
  }

  Future<void> _checkSession() async {
    // بررسی بازگشت مستقیم از Google OAuth روی وب (?admin_token=...)
    if (kIsWeb) {
      final urlTok = (Uri.base.queryParameters['admin_token'] ?? '').trim();
      if (urlTok.isNotEmpty) {
        await _verifyServerToken(urlTok);
        if (gateOpen) {
          if (mounted) setState(() => checking = false);
          return;
        }
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final until = prefs.getInt('admin_until') ?? 0;
    final verifiedEmail =
        (prefs.getString('admin_verified_email') ?? '').trim().toLowerCase();
    final isVerified = verifiedEmail == kAdminAllowedEmail &&
        (prefs.getBool('admin_email_verified') ?? false);
    final ok = isVerified && ServerClock.nowMs() < until;
    setState(() {
      emailVerified = isVerified;
      gateOpen = ok;
      checking = false;
    });
    _loadAuthConfig();
  }

  Future<void> _grant({String? emailToken, int? expiresAt}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('admin_email_verified', true);
    await prefs.setString('admin_verified_email', kAdminAllowedEmail);
    if (emailToken != null && emailToken.isNotEmpty) {
      await prefs.setString('admin_email_token', emailToken);
    }
    await prefs.setInt(
      'admin_until',
      expiresAt ??
          DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch,
    );
    setState(() {
      emailVerified = true;
      gateOpen = true;
    });
  }

  Future<void> _requestEmailOtp() async {
    final email = emailCtrl.text.trim().toLowerCase();
    if (email != kAdminAllowedEmail) {
      setState(() => message =
          trf('فقط ایمیل مجاز مدیر ({0}) اجازهٔ ورود دارد.', [kAdminAllowedEmail]));
      return;
    }
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      setState(() => message = tr('سرور احراز هویت در دسترس نیست.'));
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final resp = await Net.client.post(
            Uri.parse('$apiBase/admin/auth/request-otp'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email}),
          )
          .timeout(const Duration(seconds: 18));
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 200 && j['ok'] == true) {
        setState(() {
          otpSent = true;
          message = trf('کد تأیید ۶ رقمی به {0} ارسال شد (معتبر به مدت ۵ دقیقه).', [kAdminAllowedEmail]);
        });
      } else if (j['error'] == 'smtp_not_configured') {
        setState(() => message =
            tr('ارسال ایمیل روی سرور هنوز پیکربندی نشده است. متغیرهای SMTP_HOST / SMTP_PORT / SMTP_USER / SMTP_PASS را در .env سرور تنظیم کنید.'));
      } else if (j['error'] == 'rate_limited') {
        setState(() => message =
            tr('تعداد درخواست کد زیاد بوده است؛ لطفاً ۱۵ دقیقه دیگر تلاش کنید.'));
      } else if (j['error'] == 'email_not_allowed') {
        setState(() => message =
            trf('فقط ایمیل {0} مجاز به ورود به پنل مدیریت است.', [kAdminAllowedEmail]));
      } else {
        setState(() => message = trf('ارسال کد تأیید ناموفق بود ({0}).', [j['error'] ?? resp.statusCode]));
      }
    } catch (_) {
      setState(() => message = tr('خطا در ارتباط با سرور برای ارسال ایمیل.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _verifyEmailOtp() async {
    final email = emailCtrl.text.trim().toLowerCase();
    final code = otpCtrl.text.trim();
    if (email != kAdminAllowedEmail) {
      setState(() => message = tr('ایمیل مجاز نیست.'));
      return;
    }
    if (code.length < 6) {
      setState(() => message = tr('کد ۶ رقمی ارسال‌شده به جیمیل را کامل وارد کنید.'));
      return;
    }
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) {
      setState(() => message = tr('سرور احراز هویت در دسترس نیست.'));
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final resp = await Net.client.post(
            Uri.parse('$apiBase/admin/auth/verify-otp'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'code': code}),
          )
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 200 && j['ok'] == true) {
        await _grant(
          emailToken: '${j['token'] ?? ''}',
          expiresAt: (j['expires_at'] as num?)?.toInt(),
        );
      } else {
        setState(() => message = switch ('${j['error'] ?? ''}') {
              'otp_expired' => tr('کد منقضی شده است؛ دوباره درخواست کد بزنید.'),
              'too_many_attempts' => tr('تعداد تلاش نادرست بیش از حد بود؛ کد جدید بگیرید.'),
              'bad_code' => tr('کد واردشده اشتباه است.'),
              _ => tr('تأیید کد انجام نشد.'),
            });
      }
    } catch (_) {
      setState(() => message = tr('خطا در بررسی کد تأیید.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _biometric() async {
    if (!emailVerified) {
      setState(() => message =
          trf('ابتدا یک بار با کد تأیید جیمیل ({0}) وارد شوید تا اثر انگشت فعال شود.', [kAdminAllowedEmail]));
      return;
    }
    final auth = LocalAuthentication();
    try {
      final supported = await auth.isDeviceSupported();
      final canCheck = await auth.canCheckBiometrics;
      if (!supported && !canCheck) {
        setState(() => message = tr('بیومتریک روی این دستگاه موجود نیست — از تأیید ایمیل استفاده کنید.'));
        return;
      }
      final ok = await auth.authenticate(
        localizedReason: tr('برای ورود به پنل مدیریت، اثر انگشت خود را تأیید کنید'),
        options: const AuthenticationOptions(
            biometricOnly: true, stickyAuth: true),
      );
      if (ok) {
        await _grant();
      } else {
        setState(() => message = tr('تأیید بیومتریک انجام نشد.'));
      }
    } catch (_) {
      setState(() => message = tr('بیومتریک در دسترس نیست — از تأیید ایمیل استفاده کنید.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!gateOpen) {
      return Scaffold(
        appBar: AppBar(title:       Text(tr('پنل مدیریت'))),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Brand.navy.withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.admin_panel_settings_rounded,
                          size: 46, color: Brand.navy),
                    ),
                  ),
                  const SizedBox(height: 16),
                        Text(tr('ورود امن مدیر'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(
                    emailVerified
                        ? tr('هویت مدیر تأیید شده است — می‌توانید با اثر انگشت، رمز یا حساب Google وارد شوید.')
                        : trf('ورود با «رمز مدیریت» یا حساب Google (منحصراً {0}). پس از نخستین ورود، اثر انگشت فعال می‌شود.', [kAdminAllowedEmail]),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Brand.textMuted, fontSize: 12, height: 1.7),
                  ),
                  const SizedBox(height: 20),
                  if (emailVerified) ...[
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Brand.teal,
                          minimumSize: const Size.fromHeight(52)),
                      icon: const Icon(Icons.fingerprint_rounded, size: 26),
                      label:       Text(tr('ورود سریع با اثر انگشت')),
                      onPressed: busy ? null : _biometric,
                    ),
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 8),
                  ],
                  // روش ۱: ورود با رمز عبور مدیریت (قابل تغییر از داخل پنل)
                  if (passwordEnabled) ...[
                    TextField(
                      controller: passCtrl,
                      obscureText: !showPass,
                      textDirection: TextDirection.ltr,
                      onSubmitted: (_) => _loginWithPassword(),
                      decoration: InputDecoration(
                        labelText: tr('رمز عبور پنل مدیریت'),
                        prefixIcon: const Icon(Icons.lock_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(showPass
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded),
                          onPressed: () => setState(() => showPass = !showPass),
                        ),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Brand.navy,
                        minimumSize: const Size.fromHeight(50),
                      ),
                      onPressed: busy ? null : _loginWithPassword,
                      icon: const Icon(Icons.login_rounded, size: 22),
                      label:       Text(tr('ورود با رمز مدیریت'),
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 14),
                          Row(children: [
                      Expanded(child: Divider()),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10),
                        child: Text(tr('یا'), style: TextStyle(fontSize: 12, color: Brand.textMuted)),
                      ),
                      Expanded(child: Divider()),
                    ]),
                    const SizedBox(height: 12),
                  ],
                  // روش ۲: ورود مستقیم با حساب Google (فقط reza.ahmadi.baneh@gmail.com)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Brand.navy,
                      elevation: 1,
                      side: BorderSide(color: Brand.navy.withOpacity(0.28)),
                      minimumSize: const Size.fromHeight(50),
                    ),
                    icon: const Icon(Icons.account_circle_rounded,
                        size: 24, color: Color(0xFF4285F4)),
                    label: Text(
                      googleEnabled
                          ? trf('ورود با حساب Google ({0})', [kAdminAllowedEmail])
                          : tr('ورود با حساب Google (نیاز به تنظیم Client ID)'),
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                    ),
                    onPressed: busy ? null : _startGoogleLogin,
                  ),
                  if (otpEnabled) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                      onPressed: busy ? null : _requestEmailOtp,
                      icon: const Icon(Icons.mark_email_read_rounded, size: 20),
                      label: Text(
                        otpSent
                            ? tr('ارسال مجدد کد ۶ رقمی به جیمیل')
                            : tr('ارسال کد تأیید ۶ رقمی به جیمیل'),
                      ),
                    ),
                  ],
                  if (showTokenPaste) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: tokenCtrl,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      decoration:       InputDecoration(
                        labelText: tr('کد نشست دریافتی از صفحهٔ Google'),
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _verifyServerToken(tokenCtrl.text),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => _verifyServerToken(tokenCtrl.text),
                      icon: const Icon(Icons.verified_user_rounded),
                      label:       Text(tr('تأیید ورود Google و فعال‌سازی اثر انگشت')),
                    ),
                  ],
                  if (otpSent) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: otpCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.ltr,
                      decoration:       InputDecoration(
                        labelText: tr('کد ۶ رقمی ایمیل'),
                        hintText: '123456',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _verifyEmailOtp(),
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Brand.navy,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.verified_user_rounded),
                      label:       Text(tr('تأیید کد و فعال‌سازی اثر انگشت')),
                      onPressed: busy ? null : _verifyEmailOtp,
                    ),
                  ],
                  if (busy) ...[
                    const SizedBox(height: 12),
                    const Center(child: CircularProgressIndicator()),
                  ],
                  if (message.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: otpSent && statusLooksSent(message)
                            ? Brand.teal
                            : Brand.coral,
                        fontSize: 12,
                        height: 1.6,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }
    return _AdminShell(asRoute: widget.asRoute);
  }
}

final ValueNotifier<int> adminVerifyAlertsCount = ValueNotifier<int>(0);
final ValueNotifier<int> adminChannelReqCount = ValueNotifier<int>(0);

class _AdminShell extends StatefulWidget {
  final bool asRoute;
  const _AdminShell({this.asRoute = false});

  @override
  State<_AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<_AdminShell> {
  /// 4 تب اصلی و منظم:
  /// 0 = داشبورد دسته‌بندی‌شده
  /// 1 = امنیت و بررسی‌ها (هشدارهای تلاش ناموفق ورود · مغایرت‌ها · گزارش‌های شجره‌نامه · نشست‌ها)
  /// 2 = کاربران و ارتباطات (پیام‌ها · کاربران · کانال‌ها · گروه‌ها · رویدادها)
  /// 3 = تنظیمات و حریم
  int tab = 0;
  int securitySub = 0; // 0=alerts, 1=treeReports, 2=familyReports, 3=sessions
  int commSub = 0; // 0=messages, 1=users, 2=channels, 3=groups, 4=events
  final List<(int, int, int)> _navHistory = [];
  Timer? _pollTimer;
  int _seenTs = 0;

  void _pushNav(int nextTab, int nextSecSub, int nextCommSub) {
    if (nextTab == tab &&
        nextSecSub == securitySub &&
        nextCommSub == commSub) {
      return;
    }
    _navHistory.add((tab, securitySub, commSub));
    if (_navHistory.length > 24) _navHistory.removeAt(0);
    tab = nextTab;
    securitySub = nextSecSub;
    commSub = nextCommSub;
  }

  void _handleBack(BuildContext context) {
    if (_navHistory.isNotEmpty) {
      final prev = _navHistory.removeLast();
      setState(() {
        tab = prev.$1;
        securitySub = prev.$2;
        commSub = prev.$3;
      });
      return;
    }
    if (tab != 0) {
      setState(() => tab = 0);
      return;
    }
    backView(context);
  }

  /// مصرف برگشت سیستمی توسط ریشهٔ برنامه وقتی پنل روی اورلی است:
  /// اگر جایی داخل تب‌ها/زیرتب‌ها هستیم یک گام به عقب، وگرنه false تا ریشه
  /// خودِ پنل را ببندد و به صفحهٔ قبلی برگردد.
  bool _consumeAdminBack() {
    if (_navHistory.isNotEmpty || tab != 0 || securitySub != 0 || commSub != 0) {
      _handleBack(context);
      return true;
    }
    return false;
  }

  void selectTab(int nextTab) {
    if (!mounted) return;
    setState(() {
      if (nextTab >= 0 && nextTab <= 3) {
        _pushNav(nextTab, securitySub, commSub);
      } else if (nextTab == 5) {
        _pushNav(2, securitySub, 0);
      } else if (nextTab == 6) {
        _pushNav(1, 3, commSub);
      } else if (nextTab == 7) {
        _pushNav(1, 2, commSub);
      } else if (nextTab == 8) {
        _pushNav(1, 1, commSub);
      } else if (nextTab == 9) {
        _pushNav(3, securitySub, commSub);
      }
    });
  }

  void openSection(int mainTab, int subIndex) {
    if (!mounted) return;
    setState(() {
      _pushNav(
        mainTab,
        mainTab == 1 ? subIndex : securitySub,
        mainTab == 2 ? subIndex : commSub,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    adminUnread.addListener(_onBadge);
    adminVerifyAlertsCount.addListener(_onBadge);
    adminChannelReqCount.addListener(_onBadge);
    // ریشهٔ برنامه برای برگشت سیستمی از همین هندلر می‌پرسد (وقتی پنل روی
    // اورلی است و PopScope توکار نباید با PopScope ریشه قاطی شود).
    adminBackHandler = _consumeAdminBack;
    _bootstrapPoll();
  }

  void _onBadge() {
    if (mounted) setState(() {});
  }

  Future<void> _bootstrapPoll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _seenTs = prefs.getInt('admin_msg_seen') ?? 0;
    } catch (_) {}
    await _pollUnread();
    _pollTimer = Timer.periodic(
        const Duration(seconds: 25), (_) => _pollUnread());
  }

  Future<void> _pollUnread() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _seenTs = prefs.getInt('admin_msg_seen') ?? _seenTs;
      final msgs = await fetchAdminMessages();
      var unseen = 0;
      for (final m in msgs) {
        if (m.tsMs > _seenTs) unseen++;
      }
      adminUnread.value = unseen;
    } catch (_) {}
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase != null) {
        final prefs = await SharedPreferences.getInstance();
        final tok = prefs.getString('admin_email_token') ?? '';
        final resp = await Net.client.get(
          Uri.parse('$apiBase/admin/verify-alerts'),
          headers: {'x-admin-token': tok},
        ).timeout(const Duration(seconds: 8));
        if (resp.statusCode == 200) {
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          adminVerifyAlertsCount.value =
              (j['escalated_open'] as num?)?.toInt() ?? 0;
        }
      }
    } catch (_) {}
    try {
      await ChannelRegistry.ensureFresh();
      await ChannelRequestStore.load();
      adminChannelReqCount.value = ChannelRequestStore.activeForAdmin()
          .where((x) => !x.done)
          .length;
    } catch (_) {}
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    adminUnread.removeListener(_onBadge);
    adminVerifyAlertsCount.removeListener(_onBadge);
    adminChannelReqCount.removeListener(_onBadge);
    if (adminBackHandler == _consumeAdminBack) adminBackHandler = null;
    super.dispose();
  }

  Widget _subBar(List<({String label, IconData icon, int badge})> items,
      int active, ValueChanged<int> onPick) {
    return Container(
      width: double.infinity,
      color: const Color(0xFFF4F7F8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  selected: active == i,
                  selectedColor: Brand.navy,
                  backgroundColor: Colors.white,
                  checkmarkColor: Colors.white,
                  side: BorderSide(
                    color: active == i
                        ? Brand.navy
                        : const Color(0xFFDDE4E8),
                  ),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(items[i].icon,
                          size: 15,
                          color: active == i ? Colors.white : Brand.navy),
                      const SizedBox(width: 5),
                      Text(
                        items[i].label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: active == i ? Colors.white : Brand.navy,
                        ),
                      ),
                      if (items[i].badge > 0) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE4572E),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${items[i].badge}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  onSelected: (_) => onPick(i),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSecurityTab() {
    final views = [
      const _VerifyAlertsTab(),
      const _TreeReportsTab(),
      const _FamilyReportsTab(),
      const _OnlineUsersTab(),
      const _SessionsTab(),
      const _SoraniCorrectionsTab(),
    ];
    return Column(
      children: [
        _subBar(
          [
            (
              label: tr('هشدارهای ورود'),
              icon: Icons.warning_amber_rounded,
              badge: adminVerifyAlertsCount.value,
            ),
            (label: tr('مغایرت‌ها'), icon: Icons.merge_type_rounded, badge: 0),
            (label: tr('گزارش شجره‌نامه'), icon: Icons.fact_check_rounded, badge: 0),
            (label: tr('ورود آنلاین'), icon: Icons.circle_rounded, badge: 0),
            (label: tr('نشست‌ها'), icon: Icons.phonelink_lock_rounded, badge: 0),
            (label: tr('واژگان کردی'), icon: Icons.translate_rounded, badge: 0),
          ],
          securitySub,
          (i) => setState(() => _pushNav(1, i, commSub)),
        ),
        Expanded(child: views[securitySub]),
      ],
    );
  }

  Widget _buildCommTab() {
    final views = [
      const _MessagesTab(),
      const _UsersTab(),
      const _ChannelsTab(),
      const _GroupsTab(),
      const _EventsTab(),
      const _ChannelRequestsTab(),
    ];
    return Column(
      children: [
        _subBar(
          [
            (
              label: tr('پیام‌ها'),
              icon: Icons.mark_unread_chat_alt_rounded,
              badge: adminUnread.value,
            ),
            (label: tr('کاربران'), icon: Icons.people_rounded, badge: 0),
            (label: tr('کانال‌ها'), icon: Icons.campaign_rounded, badge: 0),
            (label: tr('گروه‌ها'), icon: Icons.groups_rounded, badge: 0),
            (label: tr('رویدادها'), icon: Icons.event_rounded, badge: 0),
            (
              label: tr('درخواست کانال'),
              icon: Icons.add_alert_rounded,
              badge: adminChannelReqCount.value,
            ),
          ],
          commSub,
          (i) => setState(() => _pushNav(2, securitySub, i)),
        ),
        Expanded(child: views[commSub]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      tr('پنل مدیریت برنامه'),
      tr('امنیت و بررسی‌ها'),
      tr('کاربران و ارتباطات'),
      tr('تنظیمات و حریم'),
    ];
    final body = switch (tab) {
      0 => const _DashboardTab(),
      1 => _buildSecurityTab(),
      2 => _buildCommTab(),
      _ => const _SettingsTab(),
    };
    final scaffold = Scaffold(
        appBar: AppBar(
          title: Text(titles[tab],
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          actions: [
            IconButton(
              tooltip: tr('تنظیمات حریم خصوصی و رمز مدیریت'),
              icon: const Icon(Icons.security_rounded, size: 21),
              onPressed: () => openView(context, const SecuritySettingsScreen()),
            ),
            IconButton(
              tooltip: tr('خروج از پنل'),
              icon: const Icon(Icons.logout_rounded, size: 20),
              onPressed: () async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setInt('admin_until', 0);
                if (context.mounted) backView(context);
              },
            ),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Brand.navy),
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label:       Text(tr('بازگشت'), style: TextStyle(fontSize: 12)),
              onPressed: () => _handleBack(context),
            ),
          ],
        ),
        body: body,
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) =>
              setState(() => _pushNav(i, securitySub, commSub)),
          backgroundColor: Colors.white,
          indicatorColor: Brand.teal.withOpacity(0.16),
          height: 66,
          destinations: [
                  NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded, color: Brand.navy),
              label: tr('داشبورد'),
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: adminVerifyAlertsCount.value > 0,
                label: Text('${adminVerifyAlertsCount.value}'),
                backgroundColor: const Color(0xFFE4572E),
                child: const Icon(Icons.admin_panel_settings_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: adminVerifyAlertsCount.value > 0,
                label: Text('${adminVerifyAlertsCount.value}'),
                backgroundColor: const Color(0xFFE4572E),
                child: const Icon(Icons.security_rounded, color: Brand.navy),
              ),
              label: tr('امنیت و بررسی'),
            ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible:
                  adminUnread.value + adminChannelReqCount.value > 0,
              label: Text('${adminUnread.value + adminChannelReqCount.value}'),
              backgroundColor: const Color(0xFFE4572E),
              child: const Icon(Icons.forum_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible:
                  adminUnread.value + adminChannelReqCount.value > 0,
              label: Text('${adminUnread.value + adminChannelReqCount.value}'),
              backgroundColor: const Color(0xFFE4572E),
              child: const Icon(Icons.forum_rounded, color: Brand.navy),
            ),
            label: tr('ارتباطات'),
          ),
                  NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded, color: Brand.navy),
              label: tr('تنظیمات'),
            ),
          ],
        ),
      );
    // وقتی پنل روی روت Navigator است (درگاه ورود مدیر)، PopScope خودش برگشت
    // داخلی بین تب‌ها را مدیریت می‌کند. وقتی روی اورلی برنامه است، ریشهٔ
    // برنامه (HomeShell) از طریق adminBackHandler از همین وضعیت می‌پرسد تا
    // فقط یک مرجع برگشت وجود داشته باشد و دکمهٔ برگشت همیشه دقیقاً یک گام
    // به عقب برود (نه پرش به خانه).
    if (!widget.asRoute) return scaffold;
    return PopScope(
      canPop: tab == 0 && _navHistory.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack(context);
      },
      child: scaffold,
    );
  }
}

class _VerifyAlertsTab extends StatefulWidget {
  const _VerifyAlertsTab();

  @override
  State<_VerifyAlertsTab> createState() => _VerifyAlertsTabState();
}

class _VerifyAlertsTabState extends State<_VerifyAlertsTab> {
  bool loading = true;
  String err = '';
  List<Map<String, dynamic>> alerts = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      err = '';
    });
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase == null) throw Exception('no server');
      final prefs = await SharedPreferences.getInstance();
      final tok = prefs.getString('admin_email_token') ?? '';
      final resp = await Net.client.get(
        Uri.parse('$apiBase/admin/verify-alerts'),
        headers: {'x-admin-token': tok},
      ).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        final raw = (j['alerts'] as List?) ?? const [];
        alerts = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        adminVerifyAlertsCount.value =
            (j['escalated_open'] as num?)?.toInt() ?? 0;
      } else {
        err = trf('خطا در دریافت هشدارها (کد {0})', [resp.statusCode]);
      }
    } catch (_) {
      err = tr('عدم دسترسی به سرور هشدارهای امنیتی.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _resolve(String id, bool resolved) async {
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase == null) return;
      final prefs = await SharedPreferences.getInstance();
      final tok = prefs.getString('admin_email_token') ?? '';
      await Net.client.post(
        Uri.parse('$apiBase/admin/verify-alerts/resolve'),
        headers: {'Content-Type': 'application/json', 'x-admin-token': tok},
        body: jsonEncode({'id': id, 'resolved': resolved, 'token': tok}),
      ).timeout(const Duration(seconds: 8));
      await _load();
    } catch (_) {}
  }

  String _fmtTime(dynamic ms) {
    final v = (ms as num?)?.toInt() ?? 0;
    if (v <= 0) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(v);
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF4F0),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFF3C6B8)),
            ),
            child:       Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Color(0xFFD64526), size: 26),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr('هر گاه شخصی تلاش کند وارد پروفایل دیگری شود و ۳ بار یا بیشتر خطا بزند، مشخصات آن پروفایل اینجا گزارش می‌شود و می‌توانید مستقیم وارد پروفایلش شوید.'),
                    style: TextStyle(fontSize: 11.8, height: 1.7, color: Color(0xFF5A2519)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (err.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(err, style: const TextStyle(color: Brand.coral)),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label:       Text(tr('تلاش مجدد')),
                      onPressed: _load,
                    ),
                  ],
                ),
              ),
            )
          else if (alerts.isEmpty)
                  Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(Icons.verified_user_rounded, size: 42, color: Brand.teal),
                    SizedBox(height: 8),
                    Text(tr('هیچ تلاش مشکوکی ثبت نشده است'),
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  ],
                ),
              ),
            )
          else
            for (final a in alerts) ...[
              Builder(builder: (_) {
                final pid = '${a['person_id'] ?? ''}';
                final pObj = AppData.instance.byId(pid);
                final pname = (pObj?.displayName.isNotEmpty == true)
                    ? pObj!.displayName
                    : ('${a['person_name'] ?? pid}');
                final failCount = (a['fail_count'] as num?)?.toInt() ?? 0;
                final escalated = a['escalated'] == true || failCount >= 3;
                final resolved = a['resolved'] == true;
                final dev = '${a['device_id'] ?? ''}';
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: resolved
                          ? const Color(0xFFDCE4E8)
                          : (escalated
                              ? const Color(0xFFE4572E)
                              : const Color(0xFFEEC9A5)),
                      width: escalated && !resolved ? 1.4 : 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: resolved
                                    ? Colors.grey.shade200
                                    : (escalated
                                        ? const Color(0xFFFFE5DD)
                                        : const Color(0xFFFFF2E0)),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                resolved
                                    ? Icons.check_circle_rounded
                                    : Icons.warning_amber_rounded,
                                color: resolved
                                    ? Colors.grey
                                    : (escalated
                                        ? const Color(0xFFD64526)
                                        : const Color(0xFFCB7A12)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    trf('پروفایل هدف: {0}', [pname]),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                      color: Brand.navy,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    trf('شناسه: {0} · آخرین تلاش: {1}', [pid, _fmtTime(a['last_ms'])]),
                                    style: const TextStyle(
                                        fontSize: 11, color: Brand.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: escalated
                                    ? const Color(0xFFD64526)
                                    : const Color(0xFFCB7A12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                trf('{0} خطا', [failCount]),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (dev.isNotEmpty)
                          Text(
                            trf('دستگاه تلاش‌کننده: {0}', [dev]),
                            style: const TextStyle(
                                fontSize: 11,
                                fontFamily: 'monospace',
                                color: Colors.black54),
                          ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                    backgroundColor: Brand.navy),
                                icon: const Icon(Icons.person_search_rounded,
                                    size: 17),
                                label:       Text(tr('مشاهده پروفایل'),
                                    style: TextStyle(fontSize: 12)),
                                onPressed: pObj == null
                                    ? null
                                    : () => openView(
                                        context, PersonScreen(personId: pid)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              icon: Icon(
                                resolved
                                    ? Icons.undo_rounded
                                    : Icons.done_all_rounded,
                                size: 17,
                              ),
                              label: Text(
                                resolved ? tr('بازگشایی') : tr('بررسی شد'),
                                style: const TextStyle(fontSize: 12),
                              ),
                              onPressed: () =>
                                  _resolve('${a['id'] ?? ''}', !resolved),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
        ],
      ),
    );
  }
}

class _DashboardTab extends StatelessWidget {
  const _DashboardTab();

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final shell = context.findAncestorStateOfType<_AdminShellState>();
    void go(int mainTab, int sub) => shell?.openSection(mainTab, sub);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        // ── هدر وضعیت کلی ──
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: Brand.gradient,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Brand.navy.withOpacity(0.18),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                    Text(
                tr('مرکز فرماندهی مدیریت'),
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr('همهٔ ابزارهای امنیتی، بررسی‌ها، ارتباطات و تنظیمات به شکل منظم دسته‌بندی شده‌اند.'),
                style: TextStyle(
                  color: Colors.white.withOpacity(0.86),
                  fontSize: 11.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              ListenableBuilder(
                listenable: Listenable.merge([adminUnread, adminVerifyAlertsCount]),
                builder: (_, __) => Row(
                  children: [
                    _heroStat(tr('افراد شجره‌نامه'), '${data.persons.length}'),
                    const SizedBox(width: 8),
                    _heroStat(tr('پیام جدید'), '${adminUnread.value}',
                        highlight: adminUnread.value > 0),
                    const SizedBox(width: 8),
                    _heroStat(tr('هشدار ورود'), '${adminVerifyAlertsCount.value}',
                        highlight: adminVerifyAlertsCount.value > 0),
                  ],
                ),
              ),
            ],
          ),
        ),

        // ── هشدار فوری در صورت وجود تلاش ناموفق ≥ ۳ ──
        if (adminVerifyAlertsCount.value > 0) ...[
          const SizedBox(height: 12),
          Material(
            color: const Color(0xFFFFEFEA),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => go(1, 0),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Color(0xFFD64526), size: 28),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        trf('{0} هشدار تلاش مشکوک برای ورود به پروفایل‌ها نیاز به بررسی شما دارد.', [adminVerifyAlertsCount.value]),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.2,
                          color: Color(0xFF7D2411),
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded,
                        color: Color(0xFFD64526)),
                  ],
                ),
              ),
            ),
          ),
        ],

        // ── هشدار درخواست ساخت کانال طایفه‌ای و تعیین شورا ──
        if (adminChannelReqCount.value > 0) ...[
          const SizedBox(height: 10),
          Material(
            color: const Color(0xFFFFF4DE),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => go(2, 5),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.campaign_rounded,
                        color: Color(0xFFB45309), size: 26),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        trf('{0} درخواست ساخت کانال طایفه‌ای و تعیین شورا در انتظار اقدام شماست.', [adminChannelReqCount.value]),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.2,
                          color: Color(0xFF78350F),
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded,
                        color: Color(0xFFB45309)),
                  ],
                ),
              ),
            ),
          ),
        ],

        // ── دسته ۱: امنیت و بررسی‌ها ──
        _sectionTitle(tr('🛡️ امنیت و بررسی‌ها')),
        _menuCard([
          _menuTile(
            icon: Icons.warning_amber_rounded,
            color: const Color(0xFFD64526),
            title: tr('هشدارهای تلاش ناموفق ورود'),
            subtitle: tr('گزارش ۳ بار یا بیشتر خطا روی پروفایل افراد + ورود مستقیم به پروفایل'),
            badge: adminVerifyAlertsCount.value,
            onTap: () => go(1, 0),
          ),
          _menuTile(
            icon: Icons.lock_rounded,
            color: Brand.teal,
            title: tr('تنظیمات حریم خصوصی و چت محارم'),
            subtitle: tr('بانوان نسل ۱۲ به بالا، محدودیت درجه ۳، چت محارم و صدور دعوت'),
            onTap: () => openView(context, const SecuritySettingsScreen()),
          ),
          _menuTile(
            icon: Icons.merge_type_rounded,
            color: const Color(0xFF6B5B95),
            title: tr('بررسی مغایرت‌های شجره‌نامه'),
            subtitle: tr('پیوندهای تکراری، خطاهای والد/فرزند و اصلاحات ساختاری'),
            onTap: () => go(1, 1),
          ),
          _menuTile(
            icon: Icons.fact_check_rounded,
            color: const Color(0xFF2D7DD2),
            title: tr('گزارش‌ها و اصلاحات شجره‌نامه'),
            subtitle: tr('درخواست‌های افزودن همسر، فرزند یا ویرایش اطلاعات توسط اعضا'),
            onTap: () => go(1, 2),
          ),
          _menuTile(
            icon: Icons.phonelink_lock_rounded,
            color: const Color(0xFF3E5C76),
            title: tr('نشست‌ها و دستگاه‌های مسدودشده'),
            subtitle: tr('مشاهدهٔ ورودها و مسدودسازی/آزادسازی دستگاه‌ها'),
            onTap: () => go(1, 3),
          ),
        ]),

        // ── دسته ۲: کاربران و ارتباطات ──
        _sectionTitle(tr('👥 کاربران و ارتباطات')),
        _menuCard([
          _menuTile(
            icon: Icons.mark_unread_chat_alt_rounded,
            color: const Color(0xFFE07A2E),
            title: tr('پیام‌ها و گزارش‌های کاربران'),
            subtitle: tr('پاسخ‌گویی به پیام‌های ارسالی به مدیریت'),
            badge: adminUnread.value,
            onTap: () => go(2, 0),
          ),
          _menuTile(
            icon: Icons.people_rounded,
            color: Brand.navy,
            title: tr('مدیریت کاربران و دسترسی‌ها'),
            subtitle: tr('جستجو، نقش‌ها و وضعیت حضور اعضا'),
            onTap: () => go(2, 1),
          ),
          _menuTile(
            icon: Icons.add_alert_rounded,
            color: const Color(0xFFB45309),
            title: tr('درخواست‌های کانال طایفه و شورا'),
            subtitle: tr('مشاهده کاربرانی که کانال و شورا ندارند و پیگیری ساخت آن'),
            badge: adminChannelReqCount.value,
            onTap: () => go(2, 5),
          ),
          _menuTile(
            icon: Icons.campaign_rounded,
            color: const Color(0xFF0E7C7B),
            title: tr('کانال‌های اطلاع‌رسانی'),
            subtitle: tr('مدیریت کانال عمومی و پیام‌های رسمی'),
            onTap: () => go(2, 2),
          ),
          _menuTile(
            icon: Icons.groups_rounded,
            color: const Color(0xFF457B9D),
            title: tr('گروه‌های خانوادگی'),
            subtitle: tr('مدیریت گروه‌ها و اعضای آن‌ها'),
            onTap: () => go(2, 3),
          ),
        ]),

        // ── دسته ۳: رویدادها و سیستم ──
        _sectionTitle(tr('🌳 رویدادها و سیستم')),
        _menuCard([
          _menuTile(
            icon: Icons.event_rounded,
            color: const Color(0xFF9B5DE5),
            title: tr('رویدادها و مناسبت‌ها'),
            subtitle: tr('ثبت و مدیریت مراسم‌ها و اطلاعیه‌های طایفه'),
            onTap: () => go(2, 4),
          ),
          _menuTile(
            icon: Icons.settings_rounded,
            color: const Color(0xFF495057),
            title: tr('تنظیمات عمومی، ورود و رمز مدیریت'),
            subtitle: tr('تغییر رمز پنل، وضعیت سرور و همگام‌سازی داده'),
            onTap: () => go(3, 0),
          ),
        ]),
      ],
    );
  }

  Widget _heroStat(String label, String value, {bool highlight = false}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: highlight
              ? const Color(0xFFE4572E).withOpacity(0.92)
              : Colors.white.withOpacity(0.16),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withOpacity(0.9),
                fontSize: 10.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
            color: Brand.navy,
          ),
        ),
      );

  Widget _menuCard(List<Widget> tiles) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE3E9EC)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 58),
            tiles[i],
          ],
        ],
      ),
    );
  }

  Widget _menuTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    int badge = 0,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, color: color, size: 22),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Brand.navy,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 10.8, color: Brand.textMuted, height: 1.45),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (badge > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              margin: const EdgeInsets.only(left: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE4572E),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$badge',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold),
              ),
            ),
          const Icon(Icons.chevron_left_rounded, color: Brand.textMuted),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _UsersTab extends StatefulWidget {
  const _UsersTab();

  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> {
  final ctrl = TextEditingController();
  List<Person> results = [];

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  void _reportDialog(Person p) {
    final note = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trf('گزارش: {0}', [p.displayName])),
        content: TextField(
          controller: note,
          maxLines: 4,
          decoration:       InputDecoration(
              hintText: tr('مشکل یا اصلاح صحیح را بنویسید…\nمثلاً: نام پدر باید محمد باشد')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child:       Text(tr('انصراف'))),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final ok = await reportPersonProblem(p, note.text.trim());
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(ok
                      ? tr('گزارش ثبت و برای بررسی ارسال شد ✓')
                      : tr('ارسال ممکن نشد'))));
            },
            child:       Text(tr('ثبت گزارش')),
          ),
        ],
      ),
    );
  }

  void _actions(Person p) {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Text(p.displayName,
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 6),
            ListTile(
              leading: const Icon(Icons.person_rounded, color: Brand.navy),
              title:       Text(tr('مشاهده‌ی مشخصات کامل')),
              onTap: () {
                Navigator.pop(ctx);
                openView(context, PersonScreen(personId: p.id));
              },
            ),
            ListTile(
              leading:
                  const Icon(Icons.card_giftcard_rounded, color: Brand.coral),
              title:       Text(tr('ساخت کد دعوت')),
              onTap: () {
                Navigator.pop(ctx);
                showInviteSheet(context, p);
              },
            ),
            ListTile(
              leading:
                  const Icon(Icons.bug_report_rounded, color: Colors.orange),
              title:       Text(tr('گزارش مشکل / اصلاح اطلاعات')),
              onTap: () {
                Navigator.pop(ctx);
                _reportDialog(p);
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_rounded, color: Brand.teal),
              title:       Text(tr('اشتراک‌گذاری اطلاعات')),
              onTap: () {
                Navigator.pop(ctx);
                Share.share(
                    '${p.displayName} — ${AppData.instance.describe(p)}');
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: AdvancedSearchField(
            storageKey: 'admin-search',
            controller: ctrl,
            initialOptions: const SearchOptions(),
            textDirection: TextDirection.rtl,
            onChanged: (query, options) => setState(() {
              results = data.searchAdvanced(
                query,
                options: options,
                limit: 30,
                canSearchSensitive: (_) => true,
              );
            }),
            decoration:       InputDecoration(
              hintText: tr('نام، سال، مکان، تماس یا زندگینامه…'),
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
        Expanded(
          child: results.isEmpty
              ?       Center(
                  child: Text(tr('نام عضو را جستجو کنید'),
                      style: TextStyle(color: Brand.textMuted)))
              : ListView.builder(
                  itemCount: results.length,
                  itemBuilder: (ctx, i) {
                    final p = results[i];
                    return Card(
                      margin:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Brand.teal.withOpacity(0.13),
                          child: Text(p.displayName.characters.first,
                              style: const TextStyle(color: Brand.navy)),
                        ),
                        title: Text(p.displayName,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13.5)),
                        subtitle: Text(data.describe(p),
                            style: const TextStyle(fontSize: 11)),
                        trailing: const Icon(Icons.more_vert_rounded),
                        onTap: () => _actions(p),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _ChannelsTab extends StatefulWidget {
  const _ChannelsTab();
  @override
  State<_ChannelsTab> createState() => _ChannelsTabState();
}

class _ChannelsTabState extends State<_ChannelsTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _filter = 'all'; // all | channel | group | open | private | deleted

  @override
  void initState() {
    super.initState();
    ChatBackendConfig.load().then((_) {
      if (mounted) setState(() {});
    });
    _refresh();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await ChannelRegistry.load();
    await FundRegistry.load();
    if (mounted) setState(() {});
  }

  Future<void> _serverSettingsDialog() async {
    final wsCtrl = TextEditingController(text: ChatBackendConfig.wsUrl ?? '');
    final apiCtrl = TextEditingController(text: ChatBackendConfig.apiUrl ?? '');
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title:       Text(tr('تنظیمات سرور چت لحظه‌ای (WebSocket)')),
        actionsAlignment: MainAxisAlignment.start,
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                    Text(
                tr('با وارد کردن آدرس سرور اختصاصی، گفتگوها با سرعت لحظه‌ای تلگرام (\u2066<۵۰ms\u2069) کار می‌کنند. اگر خالی باشد، از مسیر همگام‌سازی استاندارد سرور استفاده می‌شود.'),
                style: TextStyle(fontSize: 12, color: Brand.textMuted, height: 1.6),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: wsCtrl,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'WebSocket URL',
                  hintText: 'wss://chat.payeshschool.ir/ws',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: apiCtrl,
                textDirection: TextDirection.ltr,
                decoration:       InputDecoration(
                  labelText: tr('REST API URL (اختیاری)'),
                  hintText: 'https://chat.payeshschool.ir',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:       Text(tr('انصراف')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AABEE)),
            onPressed: () => Navigator.pop(ctx, true),
            child:       Text(tr('ذخیره و اتصال')),
          ),
        ],
      ),
    );
    if (save != true) return;
    await ChatBackendConfig.setEndpoints(ws: wsCtrl.text, api: apiCtrl.text);
    await WsChatTransport.instance.reconnectNow();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ChatBackendConfig.hasRealtimeServer
                ? tr('آدرس سرور ذخیره شد؛ در حال اتصال به WebSocket…')
                : tr('سرور لحظه‌ای غیرفعال شد؛ همگام‌سازی از مسیر استاندارد انجام می‌شود.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const tgBlue = Color(0xFF2AABEE);
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = ChannelRegistry.channels.where((c) {
      if (_filter == 'deleted') return c.deleted;
      if (c.deleted) return false;
      if (_filter == 'channel' && c.kind != 'channel') return false;
      if (_filter == 'group' && c.kind != 'group') return false;
      if (_filter == 'open' && c.mode != 'open') return false;
      if (_filter == 'private' && c.mode != 'private') return false;
      if (q.isNotEmpty && !c.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    final liveCount = ChannelRegistry.channels.where((c) => !c.deleted).length;
    final chanCount = ChannelRegistry.channels.where((c) => !c.deleted && c.kind == 'channel').length;
    final grpCount = ChannelRegistry.channels.where((c) => !c.deleted && c.kind == 'group').length;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          // کارت آمار خلاصه سبک تلگرام
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF2AABEE), Color(0xFF0088CC)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                          Expanded(
                      child: Text(
                        tr('مدیریت کانال‌ها و گروه‌ها'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        ChatBackendConfig.hasRealtimeServer
                            ? '⚡ WebSocket'
                            : tr('همگام‌سازی استاندارد'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _miniStat(toFaDigits(liveCount), tr('کل فعال')),
                    _miniStat(toFaDigits(chanCount), tr('کانال')),
                    _miniStat(toFaDigits(grpCount), tr('گروه')),
                    _miniStat(toFaDigits(FundRegistry.funds.length), tr('صندوق')),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // اکشن‌های سریع
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: tgBlue,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.add_circle_rounded, size: 19),
                  label:       Text(tr('کانال / گروه جدید'), style: TextStyle(fontSize: 12.5)),
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ChannelAdminScreen()),
                    );
                    _refresh();
                  },
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.cloud_sync_rounded, size: 18),
                label:       Text(tr('سرور چت'), style: TextStyle(fontSize: 12)),
                onPressed: _serverSettingsDialog,
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.storage_rounded, size: 18),
                label:       Text(tr('حافظه و رسانه'), style: TextStyle(fontSize: 12)),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AdminStorageScreen()),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: tr('آمار کاربران و حضور زنده'),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.analytics_rounded, color: Brand.teal),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const _AdminPresenceAnalyticsPage()),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: tr('صندوق‌های مالی'),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.account_balance_wallet_rounded, color: Brand.teal),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title:       Text(tr('صندوق‌های مالی')),
                    content: SizedBox(
                      width: double.maxFinite,
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final f in FundRegistry.funds)
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.savings_rounded, size: 18, color: Brand.teal),
                              title: Text(f.title, style: const TextStyle(fontSize: 12)),
                              subtitle: Text(
                                trf('{0} · {1} پرداخت', [f.status == 'active' ? tr('فعال') : tr('بسته'), FundRegistry.paysFor(f.id).length]),
                                style: const TextStyle(fontSize: 10),
                              ),
                            ),
                          if (FundRegistry.funds.isEmpty)
                                  Text(tr('هنوز صندوقی نیست.'), style: TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx), child:       Text(tr('بستن'))),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // جستجو و فیلتر سبک پوشه‌های تلگرام
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              hintText: tr('جستجو در نام کانال‌ها و گروه‌ها…'),
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(99),
                borderSide: BorderSide.none,
              ),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final f in       [
                  ['all', tr('همه')],
                  ['channel', tr('کانال‌ها')],
                  ['group', tr('گروه‌ها')],
                  ['open', tr('باز')],
                  ['private', tr('خصوصی')],
                  ['deleted', tr('بایگانی')],
                ])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      label: Text(f[1], style: const TextStyle(fontSize: 11)),
                      selected: _filter == f[0],
                      selectedColor: tgBlue.withValues(alpha: 0.18),
                      onSelected: (_) => setState(() => _filter = f[0]),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          if (filtered.isEmpty)
                  Padding(
              padding: EdgeInsets.all(28),
              child: Text(
                tr('موردی با این فیلتر پیدا نشد.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Brand.textMuted),
              ),
            ),

          for (final c in filtered)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE6E8EC)),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                leading: TelegramAvatar(
                  seed: c.id,
                  label: c.name,
                  size: 46,
                  icon: c.kind == 'channel'
                      ? Icons.campaign_rounded
                      : Icons.groups_rounded,
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: (c.kind == 'channel' ? tgBlue : const Color(0xFF4FAE4E))
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        c.kind == 'channel' ? tr('کانال') : tr('گروه'),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: c.kind == 'channel' ? tgBlue : const Color(0xFF4FAE4E),
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    trf('{0} عضو · {1} · شورا: {2}', [toFaDigits(ChannelRegistry.memberIds(c).length), c.mode == 'open' ? tr('باز') : tr('خصوصی'), c.councilId.isEmpty ? '—' : (AppData.instance.byId(c.councilId)?.displayName ?? c.councilId)]),
                    style: const TextStyle(fontSize: 11, color: Brand.textMuted),
                  ),
                ),
                onTap: () => ChannelSettingsSheet.open(context, c).then((_) => _refresh()),
                trailing: PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_rounded, size: 20),
                  onSelected: (v) async {
                    if (v == 'vote') {
                      await ChannelSettingsSheet.open(context, c, initialTab: 1);
                      _refresh();
                    } else if (v == 'edit') {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => ChannelAdminScreen(existing: c)),
                      );
                      _refresh();
                    } else if (v == 'info') {
                      await ChannelSettingsSheet.open(context, c);
                      _refresh();
                    } else if (v == 'del') {
                      await ChannelRegistry.remove(c);
                      _refresh();
                    }
                  },
                  itemBuilder: (_) =>       [
                    PopupMenuItem(value: 'info', child: Text(tr('اعضا و افزودن دسته‌ای'))),
                    PopupMenuItem(value: 'vote', child: Text(tr('رأی‌گیری شورا'))),
                    PopupMenuItem(value: 'edit', child: Text(tr('ویرایش کامل و شاخه‌ها'))),
                    PopupMenuItem(
                      value: 'del',
                      child: Text(tr('حذف کانال/گروه'), style: TextStyle(color: Brand.coral)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _miniStat(String v, String l) => Column(
        children: [
          Text(v,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
          Text(l,
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85), fontSize: 10.5)),
        ],
      );
}

class _GroupsTab extends StatelessWidget {
  const _GroupsTab();

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    const tgBlue = Color(0xFF2AABEE);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
              Text(tr('شاخه‌ها و گروه‌های طایفه'),
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        const SizedBox(height: 4),
              Text(
          tr('شورای هر شاخه را تعیین کنید یا با یک لمس گروه/کانال تلگرامی آن شاخه را با تمام زیرمجموعه‌هایش بسازید.'),
          style: TextStyle(fontSize: 11.5, color: Brand.textMuted, height: 1.5),
        ),
        const SizedBox(height: 10),
        for (final sc in data.clans)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE6E8EC)),
            ),
            child: ExpansionTile(
              shape: const Border(),
              leading: TelegramAvatar(
                seed: 'clan_${sc.id}',
                label: sc.name,
                size: 42,
                icon: Icons.groups_rounded,
              ),
              title: Text(sc.name,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
              subtitle: Text(
                trf('{0} نفر{1}', [toFaDigits(data.memberCount(sc.id)), sc.anchor.isNotEmpty && data.byId(sc.anchor) != null ? trf(' · جدّ: {0}', [data.byId(sc.anchor)!.displayName]) : '']),
                style: const TextStyle(fontSize: 11, color: Brand.textMuted),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (sc.desc.isNotEmpty) ...[
                        Text(sc.desc,
                            style: const TextStyle(fontSize: 11.5, color: Brand.textMuted)),
                        const SizedBox(height: 10),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.how_to_reg_rounded, size: 17),
                              label:       Text(tr('تعیین شورا'), style: TextStyle(fontSize: 11.5)),
                              onPressed: () => _councilDialog(context, sc),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: tgBlue,
                                minimumSize: const Size(0, 40),
                              ),
                              icon: const Icon(Icons.group_add_rounded, size: 17),
                              label:       Text(tr('ساخت گروه شاخه'), style: TextStyle(fontSize: 11.5)),
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ChannelAdminScreen(
                                    initialAnchorId: sc.anchor,
                                    initialName: trf('گروه {0}', [sc.name]),
                                    initialKind: 'group',
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 20),
      ],
    );
  }

  void _councilDialog(BuildContext context, SubClan sc) {
    final ctrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trf('شورای {0}', [sc.name])),
        content: TextField(
          controller: ctrl,
          decoration:
                    InputDecoration(labelText: tr('نام یا شناسه‌ی کاربر شورا')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child:       Text(tr('انصراف'))),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
                  content: Text(tr('شورا ثبت شد (در به‌روزرسانی بعدی داده‌ها اعمال می‌شود)'))));
            },
            child:       Text(tr('ثبت')),
          ),
        ],
      ),
    );
  }
}

class _MessagesTab extends StatefulWidget {
  const _MessagesTab();

  @override
  State<_MessagesTab> createState() => _MessagesTabState();
}

class _MessagesTabState extends State<_MessagesTab> {
  List<AdminMessage> msgs = [];
  bool loaded = false;
  bool busy = false;
  String? err;
  int _seenAt = 0;
  /// status per msg id: ''=pending, 'reviewed', 'read'
  final Map<String, String> _status = {};

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  /// نوع پیام و رنگ متناظر: هشدار(coral) · گزارش(orange) · درخواست(teal) · پیام عمومی(navy)
  String _msgKindCode(AdminMessage m) {
    if (m.isReport) return 'report';
    return adminKindCode(m.title, m.body);
  }

  String _msgKindName(AdminMessage m) {
    switch (_msgKindCode(m)) {
      case 'report':
        return tr('گزارش');
      case 'warn':
        return tr('هشدار');
      case 'request':
        return tr('درخواست');
      default:
        return tr('پیام');
    }
  }

  Color _msgKindColor(AdminMessage m) {
    switch (_msgKindCode(m)) {
      case 'report':
        return Brand.coral;
      case 'warn':
        return const Color(0xFFE4572E);
      case 'request':
        return Brand.teal;
      default:
        return Brand.navy;
    }
  }

  Future<void> _fetch() async {
    if (!mounted) return;
    setState(() {
      busy = true;
      err = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      _seenAt = prefs.getInt('admin_msg_seen') ?? 0;
      final m = await fetchAdminMessages();
      var maxT = _seenAt;
      for (final x in m) {
        if (x.tsMs > maxT) maxT = x.tsMs;
      }
      if (maxT > _seenAt) {
        try {
          await prefs.setInt('admin_msg_seen', maxT);
        } catch (_) {}
      }
      adminUnread.value = 0;
      if (!mounted) return;
      setState(() {
        msgs = m;
        loaded = true;
        busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        err = tr('خطا در دریافت پیام‌ها. دوباره تلاش کنید.');
        loaded = true;
        busy = false;
      });
    }
  }

  void _reply(AdminMessage m) {
    final ctrl = TextEditingController();
    final reporter = m.fromName.isNotEmpty
        ? m.fromName
        : (m.uid.isNotEmpty
            ? (AppData.instance.byId(m.uid)?.displayName ?? m.uid)
            : m.title.replaceFirst(RegExp(r'^\S+\s*'), '').trim());
    var sending = false;
    String? errMsg;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(trf('پاسخ به {0}', [reporter])),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                maxLines: 4,
                minLines: 2,
                enabled: !sending,
                decoration:       InputDecoration(hintText: tr('متن پاسخ…')),
              ),
              if (errMsg != null) ...[
                const SizedBox(height: 8),
                Text(errMsg!,
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.pop(ctx),
              child:       Text(tr('انصراف')),
            ),
            ElevatedButton(
              onPressed: sending
                  ? null
                  : () async {
                      final txt = ctrl.text.trim();
                      if (txt.isEmpty) {
                        setDlg(() => errMsg = tr('متن پاسخ را وارد کنید.'));
                        return;
                      }
                      setDlg(() {
                        sending = true;
                        errMsg = null;
                      });
                      final res =
                          await replyToUserDetailed(m.uid, reporter, txt);
                      if (res.ok) {
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                content: Text(tr('پاسخ برای کاربر ارسال شد ✓'))),
                          );
                        }
                      } else {
                        setDlg(() {
                          sending = false;
                          errMsg = switch (res.reason) {
                            'no_uid' =>
                              tr('این پیام شناسهٔ کاربر ندارد — لطفاً از طریق تماس پاسخ دهید.'),
                            'auth_401' || 'auth_403' =>
                              tr('نشست مدیریت منقضی شده است؛ یک‌بار خارج و دوباره وارد شوید.'),
                            _ =>
                              tr('ارسال پاسخ به سرور ناموفق بود. اتصال اینترنت را بررسی کنید.'),
                          };
                        });
                      }
                    },
              child: sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  :       Text(tr('ارسال پاسخ')),
            ),
          ],
        ),
      ),
    );
  }

  /// تأیید مدیر برای حذف پیام — فقط با تأیید، پیام حذف می‌شود
  Future<void> _confirmDeleteMessage(AdminMessage m, Color kindColor) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('تأیید حذف پیام')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('پیام زیر پس از تأیید نهایی حذف می‌شود:'),
                style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: kindColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8)),
              child: Text(
                m.title,
                style: const TextStyle(fontWeight: FontWeight.bold,
                    fontSize: 12),
              ),
            ),
            const SizedBox(height: 4),
            Text(m.body,
                style: const TextStyle(fontSize: 11, height: 1.5)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:       Text(tr('انصراف')),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_outline, size: 16),
            label:       Text(tr('تأیید و حذف')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      setState(() {
        _status.remove('${m.tsMs}_${m.title}');
        // از فهرست حذف کن
        msgs = msgs.where((x) => !(x.tsMs == m.tsMs && x.title == m.title))
            .toList();
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(tr('پیام حذف شد ✓'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                    loaded ? trf('پیام‌های اعضا ({0})', [msgs.length]) : tr('پیام‌های اعضا'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: busy ? null : _fetch,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: Text(busy ? tr('در حال دریافت…') : tr('بروزرسانی')),
              ),
            ],
          ),
        ),
        Expanded(
          child: !loaded
              ? const Center(child: CircularProgressIndicator())
              : err != null
                  ? Center(
                      child: Text(err!,
                          style: const TextStyle(color: Brand.coral)))
                  : msgs.isEmpty
                  ?       Center(
                      child: Text(tr('پیامی موجود نیست'),
                          style: TextStyle(color: Brand.textMuted)))
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: msgs.length,
                      itemBuilder: (ctx, i) {
                        final m = msgs[i];
                        final kind = _msgKindName(m);
                        final kindCode = _msgKindCode(m);
                        final kindColor = _msgKindColor(m);
                        final unread = m.tsMs > _seenAt;
                        final st = _status['${m.tsMs}_${m.title}'] ?? '';
                        final isPending = st == '';
                        final barColor = kindColor.withValues(alpha: 0.12);
                        return Card(
                          margin: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 4),
                          elevation: unread ? 2 : 1,
                          color: unread
                              ? barColor
                              : isPending
                                  ? barColor
                                  : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                                color: unread
                                    ? const Color(0xFFF2B138)
                                    : kindColor.withValues(alpha: 0.4),
                                width: unread ? 1.2 : 0.8),
                            // status stripe در بالا
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                height: 3,
                                color: kindColor,
                              ),
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                            kindCode == 'report'
                                                ? Icons.bug_report_rounded
                                                : kindCode == 'warn'
                                                    ? Icons.warning_amber_rounded
                                                    : kindCode == 'request'
                                                        ? Icons.forum_rounded
                                                        : Icons.message_rounded,
                                            size: 16,
                                            color: kindColor),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(m.title,
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold,
                                                  fontSize: 12.5)),
                                        ),
                                        if (unread) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets
                                                .symmetric(
                                                    horizontal: 7,
                                                    vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFE4572E),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            child:       Text(tr('جدید'),
                                                style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 9.5,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                          ),
                                        ],
                                        if (!isPending) ...[
                                          const SizedBox(width: 4),
                                          Container(
                                            padding: const EdgeInsets
                                                .symmetric(
                                                    horizontal: 6,
                                                    vertical: 2),
                                            decoration: BoxDecoration(
                                              color: kindColor
                                                  .withValues(alpha: 0.15),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            child: Text(
                                              st == 'reviewed'
                                                  ? tr('بررسی‌شده')
                                                  : tr('خوانده‌شده'),
                                              style: TextStyle(
                                                  color: kindColor,
                                                  fontSize: 9,
                                                  fontWeight:
                                                      FontWeight.bold),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    if (isPending)
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets
                                            .symmetric(
                                                horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFF8E1),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                              color: const Color(0xFFFFE082),
                                              width: 0.6),
                                        ),
                                        child: Text(
                                          tr('⏳ در انتظار تأیید مدیر'),
                                          style: const TextStyle(
                                              fontSize: 9.5,
                                              color: const Color(0xFFB45309)),
                                        ),
                                      ),
                                const SizedBox(height: 6),
                                if (m.isReport ||
                                    m.targetId.isNotEmpty ||
                                    m.uid.isNotEmpty) ...[
                                  Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.75),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                          color: const Color(0xFFEBD7B7)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (m.uid.isNotEmpty ||
                                            m.fromName.isNotEmpty) ...[
                                          Row(
                                            children: [
                                              const Icon(Icons.person_rounded,
                                                  size: 14, color: Brand.navy),
                                              const SizedBox(width: 5),
                                              Expanded(
                                                child: Text(
                                                  trf('گزارش‌دهنده: {0}{1}', [m.fromName.isNotEmpty ? m.fromName : (AppData.instance.byId(m.uid)?.displayName ?? m.uid), m.uid.isNotEmpty ? ' (${m.uid})' : '']),
                                                  style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: Brand.navy),
                                                ),
                                              ),
                                              if (m.uid.isNotEmpty)
                                                InkWell(
                                                  onTap: () => Navigator.push(
                                                    context,
                                                    MaterialPageRoute(
                                                      builder: (_) =>
                                                          PersonScreen(
                                                              personId: m.uid),
                                                    ),
                                                  ),
                                                  child:       Padding(
                                                    padding:
                                                        EdgeInsets.symmetric(
                                                            horizontal: 4,
                                                            vertical: 2),
                                                    child: Text(
                                                      tr('مشاهده پروفایل'),
                                                      style: TextStyle(
                                                          fontSize: 10.5,
                                                          color: Brand.teal,
                                                          fontWeight:
                                                              FontWeight.bold),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                        if (m.targetId.isNotEmpty ||
                                            m.targetName.isNotEmpty) ...[
                                          if (m.uid.isNotEmpty ||
                                              m.fromName.isNotEmpty)
                                            const SizedBox(height: 5),
                                          Row(
                                            children: [
                                              const Icon(
                                                  Icons.person_search_rounded,
                                                  size: 14,
                                                  color: Brand.coral),
                                              const SizedBox(width: 5),
                                              Expanded(
                                                child: Text(
                                                  trf('پروفایل دارای مغایرت: {0}{1}', [m.targetName.isNotEmpty ? m.targetName : (AppData.instance.byId(m.targetId)?.displayName ?? m.targetId), m.targetId.isNotEmpty ? ' (${m.targetId})' : '']),
                                                  style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: Color(0xFFB45309)),
                                                ),
                                              ),
                                              if (m.targetId.isNotEmpty)
                                                InkWell(
                                                  onTap: () => Navigator.push(
                                                    context,
                                                    MaterialPageRoute(
                                                      builder: (_) =>
                                                          PersonScreen(
                                                              personId:
                                                                  m.targetId),
                                                    ),
                                                  ),
                                                  child:       Padding(
                                                    padding:
                                                        EdgeInsets.symmetric(
                                                            horizontal: 4,
                                                            vertical: 2),
                                                    child: Text(
                                                      tr('بازکردن شخص'),
                                                      style: TextStyle(
                                                          fontSize: 10.5,
                                                          color: Brand.coral,
                                                          fontWeight:
                                                              FontWeight.bold),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                                  ],
                                ),
                              ),
                                Text(m.body,
                                    style: const TextStyle(fontSize: 11.5, height: 1.5)),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Text(m.time,
                                        style: const TextStyle(
                                            fontSize: 9.5,
                                            color: Brand.textMuted)),
                                    const Spacer(),
                                    if (m.aurl.isNotEmpty)
                                      IconButton(
                                        tooltip: tr('پخش پیام صوتی'),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                            minWidth: 30, minHeight: 30),
                                        icon: const Icon(
                                            Icons.play_circle_rounded,
                                            color: Brand.teal,
                                            size: 22),
                                        onPressed: () async {
                                          try {
                                            final ap = AudioPlayer();
                                            await ap.play(UrlSource(m.aurl));
                                          } catch (_) {}
                                        },
                                      ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.reply_rounded,
                                          size: 15),
                                      label:       Text(tr('پاسخ'),
                                          style: TextStyle(fontSize: 11)),
                                      onPressed: () => _reply(m),
                                    ),
                                    // دکمه‌های تأیید مدیر — فقط با تأیید قابل حذف/انتقال
                                    if (isPending)
                                      IconButton(
                                        tooltip: tr('تأیید بررسی'),
                                        padding: EdgeInsets.zero,
                                        constraints:
                                            const BoxConstraints(
                                                minWidth: 30,
                                                minHeight: 30),
                                        icon: const Icon(
                                            Icons.verified_rounded,
                                            size: 20,
                                            color: Brand.teal),
                                        onPressed: () => setState(() =>
                                            _status['${m.tsMs}_${m.title}'] =
                                                'reviewed'),
                                      ),
                                    if (!isPending)
                                      IconButton(
                                        tooltip: tr('حذف پیام'),
                                        padding: EdgeInsets.zero,
                                        constraints:
                                            const BoxConstraints(
                                                minWidth: 30,
                                                minHeight: 30),
                                        icon: const Icon(Icons.delete_outline,
                                            size: 20, color: Brand.coral),
                                        onPressed: () =>
                                            _confirmDeleteMessage(m, kindColor),
                                      ),
                                    if (!isPending)
                                      IconButton(
                                        tooltip: tr('بازگرداندن به انتظار'),
                                        padding: EdgeInsets.zero,
                                        constraints:
                                            const BoxConstraints(
                                                minWidth: 30,
                                                minHeight: 30),
                                        icon: const Icon(
                                            Icons.hourglass_top_rounded,
                                            size: 20,
                                            color: Brand.textMuted),
                                        onPressed: () => setState(() =>
                                            _status.remove(
                                                '${m.tsMs}_${m.title}')),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _OnlineUsersTab extends StatefulWidget {
  const _OnlineUsersTab();
  @override
  State<_OnlineUsersTab> createState() => _OnlineUsersTabState();
}

class _OnlineUsersTabState extends State<_OnlineUsersTab> {
  List<Map<String, dynamic>> online = [];
  bool loading = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await ChatService.syncLatest('presence', 'presence_cache', 'id');
    if (!mounted) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final onlineMs = 75 * 1000;
    final filtered = list
        .where((m) => '${m['ty'] ?? ''}' == 'pres' &&
            '${m['pid'] ?? ''}'.isNotEmpty &&
            ((m['t'] ?? 0) as num).toInt() > now - onlineMs)
        .toList();
    setState(() {
      online = filtered;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                    loading ? tr('در حال دریافت…') : trf('ورود آنلاین ({0})', [online.length]),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              TextButton.icon(
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label:       Text(tr('بروزرسانی'),
                    style: TextStyle(fontSize: 11)),
                onPressed: () => _load(),
              ),
            ],
          ),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : online.isEmpty
                  ?       Center(
                      child: Text(tr('هيچ کاربر آنلاینی موجود نیست'),
                          style: TextStyle(color: Brand.textMuted)))
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      itemCount: online.length,
                      itemBuilder: (ctx, i) {
                        final m = online[i];
                        final uid = '${m['pid'] ?? ''}';
                        final p = AppData.instance.byId(uid);
                        final name =
                            p?.displayName ?? (uid.isEmpty ? tr('کاربر مهمان') : uid);
                        final place = (p?.birthPlace?.isNotEmpty ?? false)
                            ? soraniIfCkb(p!.birthPlace)
                            : ((p?.address?.isNotEmpty ?? false)
                                ? soraniIfCkb(p!.address)
                                : tr('نامشخص'));
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            leading: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                  color: const Color(0xFFE8F5E9),
                                  borderRadius: BorderRadius.circular(20)),
                              child: const Icon(Icons.circle_rounded,
                                  color: Brand.teal, size: 20),
                            ),
                            title: Text(name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12.5)),
                            subtitle: Text(
                                trf('🟢 آنلاین · {0} · {1}', [place, uid]),
                                style: const TextStyle(fontSize: 10)),
                            onTap: uid.isNotEmpty
                                ? () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) =>
                                            PersonScreen(personId: uid)))
                                : null,
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _SessionsTab extends StatefulWidget {
  const _SessionsTab();
  @override
  State<_SessionsTab> createState() => _SessionsTabState();
}

class _SessionsTabState extends State<_SessionsTab> {
  List<UserSession> all = [];
  bool loading = true;
  /// uid → پاسخ مدیر به هشدار چند‌دستگاهی (در پنل نمایش‌داده شود)
  final Map<String, String> _adminReplies = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await Blocklist.load();
    final l = await Sessions.all();
    if (!mounted) return;
    setState(() {
      all = l..sort((a, b) => b.t.compareTo(a.t));
      loading = false;
    });
  }

  /// ارسال هشدار به مدیر (صندوق پیام) برای ورود چند‌دستگاهی
  Future<void> _notifyAdminMultiDevice(String uid, String name) async {
    await sendToAdmin(
      tr('هشدار ورود چند‌دستگاهی'),
      'کاربر «${name.isEmpty ? uid : name}» ($uid) در ۷ روز اخیر با '
      'چند دستگاه وارد شده است. لطفاً بررسی کنید آیا این ورود به '
      'خود کاربر مربوط است یا خیر.',
      uid: uid,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr('هشدار برای مدیر ارسال شد ✓'))),
      );
    }
  }

  /// پاسخ مدیر به هشدار چند‌دستگاهی — در پنل نمایش داده شود + پیام چت به کاربر
  Future<void> _replyMultiDevice(String uid, String name) async {
    final ctrl = TextEditingController();
    var sending = false;
    String? errMsg;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
              trf('پاسخ به هشدار چند‌دستگاهی: {0}', [name.isEmpty ? uid : name])),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                maxLines: 4,
                minLines: 2,
                enabled: !sending,
                decoration:
                          InputDecoration(hintText: tr('متن پاسخ برای کاربر…')),
              ),
              if (errMsg != null) ...[
                const SizedBox(height: 8),
                Text(errMsg!,
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.pop(ctx),
              child:       Text(tr('انصراف')),
            ),
            ElevatedButton(
              onPressed: sending
                  ? null
                  : () async {
                      final txt = ctrl.text.trim();
                      if (txt.isEmpty) {
                        setDlg(() => errMsg = tr('متن پاسخ را وارد کنید.'));
                        return;
                      }
                      setDlg(() {
                        sending = true;
                        errMsg = null;
                      });
                      setState(() => _adminReplies[uid] = txt);
                      final res = await replyToUserDetailed(uid, name, txt);
                      if (!ctx.mounted) return;
                      setDlg(() => sending = false);
                      if (res.ok) {
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                content: Text(tr('پاسخ برای کاربر ارسال شد ✓'))),
                          );
                        }
                      } else {
                        setDlg(() {
                          errMsg = tr('ارسال پاسخ ناموفق بود.');
                        });
                      }
                    },
              child: sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  :       Text(tr('ارسال پاسخ')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // هشدارها: کاربرانی که در ۷ روز اخیر با چند دستگاه وارد شده‌اند
    final weekAgo =
        DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch;
    final byUser = <String, List<UserSession>>{};
    for (final s in all) {
      if (s.t > weekAgo) byUser.putIfAbsent(s.uid, () => []).add(s);
    }
    final alerts = <String, List<UserSession>>{};
    byUser.forEach((uid, list) {
      // هویت دستگاه = du (شناسهٔ پایدار) یا device
      final devices = list.map((e) => e.du.isNotEmpty ? e.du : e.device).toSet();
      if (devices.length > 1) alerts[uid] = list;
    });
    return loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (alerts.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: const Color(0xFFFFE9E5),
                      borderRadius: BorderRadius.circular(12)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded,
                              color: Brand.coral),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                                trf('⚠️ {0} کاربر با چند دستگاه وارد شده‌اند', [alerts.length]),
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Brand.coral)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final e in alerts.entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                              trf('• {0} — {1} دستگاه', [e.value.first.name.isEmpty ? e.key : e.value.first.name, e.value.map((s) => s.device).toSet().length]),
                              style: const TextStyle(fontSize: 11)),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              _blockBox(),
              const SizedBox(height: 12),
                    Text(tr('آخرین ورودها'),
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 8),
              for (final s in all.take(60))
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.devices_rounded,
                        size: 18,
                        color: s.t > weekAgo ? Brand.teal : Brand.textMuted),
                    title: Text(
                        '${s.name.trim().isEmpty ? (s.uid.trim().isEmpty ? "کاربر مهمان" : s.uid) : s.name} — ${_prettyDevice(s.device)}',
                        style: const TextStyle(fontSize: 11.5)),
                    subtitle: Text(
                        '${s.city.isEmpty ? s.ip : '${s.city} (${s.ip})'} · ${_fmt(s.t)}',
                        style: const TextStyle(fontSize: 9.5)),
                    onTap: s.uid.isNotEmpty
                        ? () => openView(
                            context,
                            PersonScreen(personId: s.uid))
                        : null,
                  ),
                ),
            ],
          );
  }

  String _prettyDevice(String raw) {
    final s = raw.trim();
    if (s.isEmpty || s == 'نامشخص' || s == 'نادیار' || s.toLowerCase() == 'unknown') {
      return tr('دستگاه نامشخص');
    }
    if (s.toLowerCase().contains('android') &&
        RegExp(r'[A-Z0-9]{4,}\.[0-9]{6}\.[0-9]{3}').hasMatch(s)) {
      return tr('گوشی اندروید');
    }
    if (s.toLowerCase().contains('ios') || s.toLowerCase().contains('iphone')) {
      return tr('آیفون (iOS)');
    }
    if (labelLooksWebBrowser(s)) {
      return tr('مرورگر وب');
    }
    // اگر دستگاه خود عنوان مدل دقیق است (مثل «SM-G991B» از device_info_plus)،
    // مستقیم آن را نمایش می‌دهیم؛ به این ترتیب مدیر مدل دقیق گوشی را می‌بیند.
    return s;
  }

  Widget _blockBox() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: const Color(0xFFF3F0FF),
          borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
                Text(tr('🚫 لیست سیاه دستگاه‌ها'),
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: Brand.navy)),
          const SizedBox(height: 6),
          if (Blocklist.devices.isEmpty)
                  Text(tr('دستگاهی مسدود نشده است.'),
                style: TextStyle(fontSize: 11, color: Brand.textMuted))
          else
            for (final d in Blocklist.devices)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.block_rounded,
                    size: 16, color: Brand.coral),
                title: Text(d, style: const TextStyle(fontSize: 11)),
                trailing: TextButton(
                  child:       Text(tr('خروج از لیست سیاه'),
                      style: TextStyle(fontSize: 10.5)),
                  onPressed: () async {
                    await Blocklist.unblock(d);
                    setState(() {});
                  },
                ),
              ),
        ],
      ),
    );
  }

  String _fmt(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    return FundRegistry.faJalaliDateTime(d);
  }
}

class _FamilyReportsTab extends StatefulWidget {
  const _FamilyReportsTab();
  @override
  State<_FamilyReportsTab> createState() => _FamilyReportsTabState();
}

class _FamilyReportsTabState extends State<_FamilyReportsTab> {
  List<Map<String, dynamic>> reports = [];
  /// uid → زمان تأیید مدیر
  final approvedAt = <String, int>{};
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list =
        await ChatService.syncLatest('family_reports', 'famrep_cache', 'id');
    if (!mounted) return;
    final done = <String, int>{};
    for (final m in list) {
      if ('${m['ty']}' == 'famrep_done') {
        // کلید اصلی، شناسهٔ خودِ گزارش است؛ uid برای پیام‌های قدیمی
        final rid = '${m['rid']}';
        final uid = '${m['uid']}';
        final key = rid.isNotEmpty ? rid : uid;
        final t = ((m['t'] ?? 0) as num).toInt();
        if (key.isNotEmpty && (done[key] == null || t > done[key]!)) {
          done[key] = t;
        }
      }
    }
    setState(() {
      reports = list
          .where((m) => '${m['ty']}' == 'famrep')
          .toList()
        ..sort((a, b) => ((b['t'] ?? 0) as num).compareTo((a['t'] ?? 0) as num));
      approvedAt
        ..clear()
        ..addAll(done);
      loading = false;
    });
  }

  /// تأیید گزارش → ثبت در کانال + اطلاع «اطلاعات شما آپدیت شد» فقط به خود کاربر
  Future<void> _approve(Map<String, dynamic> r) async {
    final uid = '${r['uid']}';
    final name = '${r['name'] ?? ''}';
    final now = DateTime.now().millisecondsSinceEpoch;
    await ChatService.post('family_reports', {
      'ty': 'famrep_done',
      'id': 'frd_${uid}_$now',
      'uid': uid,
      'rid': '${r['id']}',
      'name': name,
      't': now,
    });
    await ChatService.post('public', {
      'ty': 'msg',
      'id': 'ap_$now',
      'to': uid,
      'n': tr('✅ اطلاعات شما آپدیت شد'),
      'x': tr('گزارش شجره‌نامه شما توسط مدیر بررسی و تأیید شد. در بخش «اطلاعات خانوار» می‌توانید اطلاعات را ببینید.'),
      'i': 'admin',
      't': now,
    });
    if (mounted) {
      setState(() => approvedAt[uid] = now);
      ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
          content: Text(tr('گزارش تأیید شد و به کاربر اطلاع داده شد ✓'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(trf('گزارش‌های شجره‌نامه ({0} مورد)', [reports.length]),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                if (reports.isEmpty)
                        Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(tr('هنوز گزارشی ثبت نشده است.'),
                        style: TextStyle(color: Brand.textMuted)),
                  ),
                for (final r in reports) _reportCard(r),
              ],
            ),
          );
  }

  Widget _reportCard(Map<String, dynamic> r) {
    final items = <Map<String, dynamic>>[];
    final raw = r['items'];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) items.add(Map<String, dynamic>.from(e));
      }
    }
    final uid = '${r['uid']}';
    final okT = approvedAt['${r['id']}'] ?? approvedAt[uid];
    final ts = ((r['t'] ?? 0) as num).toInt();
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => FamilyReportDetailScreen(
                report: r, approvedAt: okT, onApprove: () => _approve(r)))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.person_rounded, size: 16, color: Brand.teal),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('${r['name'] ?? r['uid'] ?? ''}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5)),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                        color: okT != null
                            ? const Color(0xFFE7F6EC)
                            : const Color(0xFFFFF6EC),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: okT != null
                                ? const Color(0xFF2E9E5B)
                                : Brand.coral)),
                    child: Text(
                        okT != null ? tr('✓ تأیید شد') : tr('در انتظار تأیید'),
                        style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: okT != null
                                ? const Color(0xFF2E9E5B)
                                : Brand.coral)),
                  ),
                  const SizedBox(width: 6),
                  Text(
                      FundRegistry.faJalaliDateTime(d),
                      style:
                          const TextStyle(fontSize: 9.5, color: Brand.textMuted)),
                ],
              ),
              const Divider(height: 12),
              for (final it in items.take(3)) _itemRow(it),
              if (items.length > 3)
                Text(trf('… و {0} مورد دیگر (برای دیدن کامل بزنید)', [items.length - 3]),
                    style: const TextStyle(
                        fontSize: 10, color: Brand.textMuted)),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => FamilyReportDetailScreen(
                                report: r,
                                approvedAt: okT,
                                onApprove: () => _approve(r)))),
                    icon: const Icon(Icons.visibility_rounded, size: 15),
                    label:       Text(tr('جزئیات نسبت‌ها'),
                        style: TextStyle(fontSize: 11)),
                  ),
                  if (okT == null)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2E9E5B),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8)),
                      onPressed: () => _approve(r),
                      icon: const Icon(Icons.verified_rounded, size: 15),
                      label:       Text(tr('تأیید و اعمال + اطلاع به کاربر'),
                          style: TextStyle(fontSize: 10.5)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _itemRow(Map<String, dynamic> it) => familyReportItemRow(it);
}

/// نمایش حرفه‌ای یک ردیف گزارش — نسبت‌ها کاملاً واضح برای ورود دستی مدیر
Widget familyReportItemRow(Map<String, dynamic> it) {
  final st = '${it['st'] ?? 'ok'}';
  final role = '${it['role'] ?? ''}';
  final name = '${it['name'] ?? ''}';
  final fix = '${it['fix'] ?? ''}';
  final bagz = it['bagzadeh'] == true;
  final father = '${it['father'] ?? ''}';
  final mother = '${it['mother'] ?? ''}';
  final tribe = it['tribe'] == true || bagz;
  final pid = '${it['pid'] ?? ''}';

  Widget line(IconData ic, Color c, String txt) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(ic, size: 16, color: c),
            const SizedBox(width: 6),
            Expanded(
                child: Text(txt,
                    style: const TextStyle(fontSize: 11.5, height: 1.6))),
          ],
        ),
      );

  final buf = StringBuffer();
  if (st == 'add') {
    buf.write('«$name»');
    if (role.isNotEmpty) buf.write(' — $role');
    if (father.isNotEmpty) buf.write(trf(' — پدرش: {0}', [father]));
    if (mother.isNotEmpty) buf.write(trf(' — مادرش: {0}', [mother]));
    return line(Icons.person_add_rounded, const Color(0xFF2E9E5B),
        trf('➕ افزودن: {0}', [buf]));
  }
  if (st == 'spouseinfo') {
    buf.write(name);
    if (bagz) buf.write(trf(' — از طایفه (پدرش: {0})', [father]));
    return line(
        Icons.favorite_rounded, Brand.coral, trf('🌹 مادر/همسر: {0}', [buf]));
  }
  // ok یا fix
  final title = pid.isNotEmpty && name.isEmpty ? pid : (name.isNotEmpty ? name : pid);
  if (st == 'fix') {
    buf.write(trf('«{0}» ← نام درست: «{1}»', [title.isEmpty ? '—' : title, fix]));
  } else {
    buf.write(trf('«{0}» ✓ تأیید شد', [title.isEmpty ? '—' : title]));
  }
  final txt = role.isNotEmpty ? '$role: $buf' : '$buf';
  final rows = <Widget>[
    line(st == 'fix' ? Icons.cancel_rounded : Icons.check_circle_rounded,
        st == 'fix' ? Brand.coral : const Color(0xFF2E9E5B), txt)
  ];
  if (father.isNotEmpty || mother.isNotEmpty || tribe) {
    final sub = StringBuffer();
    if (father.isNotEmpty) sub.write(trf('پدر: {0}', [father]));
    if (mother.isNotEmpty) {
      if (sub.isNotEmpty) sub.write('  ·  ');
      sub.write(trf('مادر: {0}', [mother]));
    }
    if (sub.isNotEmpty) {
      rows.add(Padding(
        padding: const EdgeInsets.only(right: 22, bottom: 6),
        child: Text('👤 $sub',
            style: const TextStyle(fontSize: 11, color: Brand.navy)),
      ));
    }
    if (tribe) {
      rows.add(Padding(
        padding: const EdgeInsets.only(right: 22, bottom: 6),
        child: Text(trf('◆ {0} از طایفه میرمحمدخان — وارد شجره‌نامه شود', [role.isEmpty ? tr('این نسبت') : role]),
            style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFF2A9D8F))),
      ));
    }
  }
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
}

/// صفحهٔ جزئیات یک گزارش — همهٔ نسبت‌ها واضح + تأیید
class FamilyReportDetailScreen extends StatelessWidget {
  final Map<String, dynamic> report;
  final int? approvedAt;
  final Future<void> Function() onApprove;
  const FamilyReportDetailScreen(
      {super.key,
      required this.report,
      required this.approvedAt,
      required this.onApprove});

  @override
  Widget build(BuildContext context) {
    final items = <Map<String, dynamic>>[];
    final raw = report['items'];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) items.add(Map<String, dynamic>.from(e));
      }
    }
    final ts = ((report['t'] ?? 0) as num).toInt();
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(trf('گزارش: {0}', [report['name'] ?? report['uid'] ?? ''])),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE0DAD2))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${report['name'] ?? ''}  (${report['uid'] ?? ''})',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 4),
                Text(
                    trf('ارسال: {0}', [FundRegistry.faJalaliDateTime(d)]) +
                    '${approvedAt != null ? '  ·  ✓ تأیید شد' : '  ·  در انتظار تأیید'}',
                    style: const TextStyle(
                        fontSize: 11,
                        color: Brand.textMuted)),
              ],
            ),
          ),
          const SizedBox(height: 12),
                Text(tr('نسبت‌ها:'),
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                  color: Brand.navy)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE0DAD2))),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final it in items) familyReportItemRow(it),
                ]),
          ),
          const SizedBox(height: 18),
          if (approvedAt == null)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E9E5B),
                    padding: const EdgeInsets.symmetric(vertical: 13)),
                icon: const Icon(Icons.verified_rounded, size: 18),
                label:       Text(
                    tr('تأیید و اعمال + اطلاع «اطلاعات شما آپدیت شد» به کاربر'),
                    style: TextStyle(fontSize: 12)),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title:       Text(tr('تأیید گزارش')),
                      content:       Text(
                          tr('گزارش بررسی و اطلاعات شجره‌نامه اعمال شود و به کاربر اطلاع داده شود؟')),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child:       Text(tr('انصراف'))),
                        ElevatedButton(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2E9E5B)),
                            onPressed: () => Navigator.pop(ctx, true),
                            child:       Text(tr('تأیید'))),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await onApprove();
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: const Color(0xFFE7F6EC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF2E9E5B))),
              child:       Text(tr('✓ این گزارش تأیید و اعمال شد و به کاربر اطلاع داده شد.'),
                  style: TextStyle(fontSize: 12, color: Brand.navy)),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _AdminPresenceAnalyticsPage extends StatefulWidget {
  const _AdminPresenceAnalyticsPage();
  @override
  State<_AdminPresenceAnalyticsPage> createState() =>
      _AdminPresenceAnalyticsPageState();
}

class _AdminPresenceAnalyticsPageState
    extends State<_AdminPresenceAnalyticsPage> {
  bool _refreshing = false;

  Future<void> _doRefresh() async {
    setState(() => _refreshing = true);
    try {
      await PresenceService.syncNow(force: true);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title:       Text(tr('آمار کاربران و حضور زنده'))),
        body: ValueListenableBuilder<int>(
          valueListenable: PresenceService.version,
          builder: (_, __, ___) => ListView(
            padding: const EdgeInsets.all(12),
            children: [
              AdminPresenceAnalyticsPanel(
                analytics: PresenceService.buildAnalytics(),
                refreshing: _refreshing,
                onRefresh: _doRefresh,
                onPickFilter: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsTab extends StatefulWidget {
  const _SettingsTab();

  @override
  State<_SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<_SettingsTab> {
  Widget _gwCard() {
    final fundList = FundRegistry.funds.toList()
      ..sort((a, b) => a.no.compareTo(b.no));
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE8E2D8))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
                Text(tr('درگاه پرداخت صندوق‌ها'),
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          const SizedBox(height: 8),
          DropdownButton<String>(
            value: Gateway.config.provider,
            isExpanded: true,
            items:       [
              DropdownMenuItem(value: 'mock', child: Text(tr('درگاه آزمایشی'))),
              DropdownMenuItem(value: 'zarinpal', child: Text(tr('زرین‌پال'))),
              DropdownMenuItem(value: 'idpay', child: Text(tr('آیدی‌پی'))),
              DropdownMenuItem(value: 'zibal', child: Text(tr('زیبال'))),
            ],
            onChanged: (v) =>
                setState(() => Gateway.config.provider = v ?? 'mock'),
          ),
          TextField(
            decoration:       InputDecoration(
                labelText: tr('شناسه‌ی پذیرنده (Merchant ID)')),
            onChanged: (v) => Gateway.config.merchantId = v.trim(),
            controller: TextEditingController(text: Gateway.config.merchantId),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            icon: const Icon(Icons.save_rounded, size: 16),
            label:       Text(tr('ذخیره‌ی تنظیمات درگاه')),
            onPressed: () async {
              await Gateway.save();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('تنظیمات درگاه ذخیره شد'))));
                setState(() {});
              }
            },
          ),
          const Divider(height: 22),
                Text(tr('تنظیمات اختصاصی هر صندوق'),
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          const SizedBox(height: 4),
                Text(
              tr('هر صندوق می‌تواند شماره حساب/کارت و لینک پرداخت جداگانه داشته باشد؛ ابتدا صندوق را انتخاب کنید.'),
              style: TextStyle(fontSize: 10.5, color: Brand.textMuted)),
          const SizedBox(height: 8),
          DropdownButton<String>(
            value: _gwFundId,
            isExpanded: true,
            hint:       Text(tr('…انتخاب صندوق')),
            items: [
              for (final f in fundList)
                DropdownMenuItem(
                    value: f.id,
                    child: Text(
                        f.no > 0 ? trf('صندوق {0} — {1}', [f.no, f.title]) : f.title,
                        style: const TextStyle(fontSize: 12.5))),
            ],
            onChanged: _pickGwFund,
          ),
          if (_gwFundId != null) ...[
            TextField(
              controller: gwCardCtrl,
              decoration:       InputDecoration(
                  labelText: tr('شماره حساب/کارت شورا برای این صندوق'),
                  isDense: true),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: gwLinkCtrl,
              decoration:       InputDecoration(
                  labelText: tr('لینک پرداخت اختصاصی این صندوق'),
                  isDense: true),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              icon: const Icon(Icons.save_rounded, size: 16),
              label:       Text(tr('ذخیرهٔ اطلاعات صندوق انتخاب‌شده')),
              onPressed: () async {
                final hit = FundRegistry.funds
                    .where((x) => x.id == _gwFundId);
                final f = hit.isEmpty ? null : hit.first;
                if (f == null) return;
                f.cardNumber = gwCardCtrl.text.trim();
                f.gatewayLink = gwLinkCtrl.text.trim();
                final ok = await FundRegistry.saveFund(f);
                if (mounted) {
                  setState(() => gwMsg =
                      ok ? tr('ذخیره شد ✓') : tr('ذخیره ناموفق — دوباره تلاش کنید'));
                }
              },
            ),
            if (gwMsg.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(gwMsg,
                  style: const TextStyle(fontSize: 11, color: Brand.teal)),
            ],
          ],
        ],
      ),
    );
  }

  final oldCtrl = TextEditingController();
  final newCtrl = TextEditingController();
  final new2Ctrl = TextEditingController();
  String msg = '';

  // — درگاه هر صندوق: انتخاب صندوق + شماره حساب/لینک پرداخت اختصاصی —
  String? _gwFundId;
  final gwCardCtrl = TextEditingController();
  final gwLinkCtrl = TextEditingController();
  String gwMsg = '';

  @override
  void initState() {
    super.initState();
    FundRegistry.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    oldCtrl.dispose();
    newCtrl.dispose();
    new2Ctrl.dispose();
    gwCardCtrl.dispose();
    gwLinkCtrl.dispose();
    super.dispose();
  }

  void _pickGwFund(String? id) {
    final hit = FundRegistry.funds.where((x) => x.id == id);
    final f = hit.isEmpty ? null : hit.first;
    setState(() {
      _gwFundId = id;
      gwCardCtrl.text = f?.cardNumber ?? '';
      gwLinkCtrl.text = f?.gatewayLink ?? '';
      gwMsg = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // — ورودی پیشرفتهٔ امنیت — با الگوی ListTile (همان الگوی کارت‌های سالم)
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.security_rounded,
                color: Color(0xFF1D3557), size: 26),
            title:       Text(tr('امنیت و حریم خصوصی'),
                style: TextStyle(
                    color: Brand.navy,
                    fontWeight: FontWeight.bold,
                    fontSize: 14)),
            subtitle:       Text(
                tr('محدودیت دیدن اطلاعات خانم‌ها، شماره تلفن، دستگاه‌ها و رمز پنل'),
                style: TextStyle(color: Brand.textMuted, fontSize: 10.5)),
            trailing: ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: Brand.navy,
                  foregroundColor: Colors.white,
                  // اندازهٔ مستقل: minimumSize تم (Size.fromHeight) در slot
                  // افقی trailing کل عرض را می‌گرفت و متن‌ها را صفر-عرض می‌کرد
                  minimumSize: const Size(84, 44)),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const SecuritySettingsScreen())),
              child:       Text(tr('ورود'), style: TextStyle(fontSize: 12)),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _gwCard(),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children:       [
                Icon(Icons.verified_user_rounded, color: Brand.teal, size: 24),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('امنیت ورود پنل مدیریت'),
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      SizedBox(height: 6),
                      Text(
                        tr('ورود به پنل مدیریت با رمز مدیریت یا تأیید کد ۶ رقمی جیمیل ') +
                        tr('reza.ahmadi.baneh@gmail.com انجام می‌شود و پس از نخستین ورود، ') +
                        tr('ورود سریع با اثر انگشت نیز فعال خواهد بود.'),
                        style: TextStyle(fontSize: 12, height: 1.7, color: Brand.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                      Text(tr('همگام‌سازی و به‌روزرسانی'),
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ValueListenableBuilder<String>(
                  valueListenable: FamilyEchoSync.status,
                  builder: (ctx, s, _) => Text(
                      s.isEmpty ? tr('وضعیت Family Echo: —') : s,
                      style: const TextStyle(
                          fontSize: 11.5, color: Brand.textMuted)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.cloud_sync_rounded),
                        label:       Text(tr('همگام‌سازی Family Echo')),
                        onPressed: () async {
                          FamilyEchoSync.status.value = tr('در حال بررسی…');
                          await Updater.checkAll(forceFeSync: true);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.system_update_rounded),
                        label:       Text(tr('بررسی به‌روزرسانی')),
                        onPressed: () async {
                          await Updater.checkAll();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(Updater.updateDownloadUrl.value !=
                                      null
                                  ? tr('نسخه‌ی جدید موجود است — به‌روزرسانی خودکار در حال انجام است.')
                                  : tr('شما از آخرین نسخه استفاده می‌کنید ✓'))));
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(trf('نسخه‌ی فعلی برنامه: {0}', [Updater.currentAppVersion]),
                    style: const TextStyle(
                        fontSize: 11, color: Brand.textMuted)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}


class _EventsTab extends StatefulWidget {
  const _EventsTab();
  @override
  State<_EventsTab> createState() => _EventsTabState();
}

class _EventsTabState extends State<_EventsTab> {
  final ti = TextEditingController();
  final wh = TextEditingController();
  final pl = TextEditingController();
  final de = TextEditingController();
  List<Map<String, dynamic>> mine = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    ti.dispose();
    wh.dispose();
    pl.dispose();
    de.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await ChatService.loadLocal('events_mine');
    if (mounted) setState(() => mine = list);
  }

  Map<String, dynamic> _payload(Map<String, dynamic> e) => {
        'k': e['k'],
        'i': e['i'],
        'ti': e['ti'],
        'wh': e['wh'],
        'pl': e['pl'],
        'de': e['de'],
        't': e['t'],
      };

  Future<void> _publish() async {
    if (ti.text.trim().isEmpty) return;
    setState(() => busy = true);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final ev = {
      'k': 'ev$ts',
      'i': Session.myId,
      'ti': ti.text.trim(),
      'wh': wh.text.trim(),
      'pl': pl.text.trim(),
      'de': de.text.trim(),
      't': ts,
    };
    final ok = await ChatService.post('events', _payload(ev));
    if (ok) {
      mine = [ev, ...mine];
      final cache = await ChatService.loadLocal('events_cache');
      await ChatService.saveLocal('events_cache', [ev, ...cache]);
      await ChatService.saveLocal('events_mine', mine);
      ti.clear();
      wh.clear();
      pl.clear();
      de.clear();
    }
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok ? tr('رویداد اعلام شد ✓') : tr('ارسال نشد؛ اینترنت را بررسی کنید'))));
  }

  Future<void> _repost() async {
    setState(() => busy = true);
    var n = 0;
    for (final e in mine) {
      if (await ChatService.post('events', _payload(e))) n++;
    }
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('{0} رویداد دوباره اعلام شد ✓', [n]))));
  }

  Future<void> _delete(Map<String, dynamic> e) async {
    mine = mine.where((x) => x['k'] != e['k']).toList();
    await ChatService.saveLocal('events_mine', mine);
    final cache = await ChatService.loadLocal('events_cache');
    cache.removeWhere((x) => x['k'] == e['k']);
    await ChatService.saveLocal('events_cache', cache);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                      Text(tr('اعلام برنامه‌ی جدید'),
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                TextField(
                    controller: ti,
                    decoration:       InputDecoration(
                        labelText: tr('عنوان برنامه'), border: OutlineInputBorder())),
                const SizedBox(height: 8),
                TextField(
                    controller: wh,
                    decoration:       InputDecoration(
                        labelText: tr('زمان (مثلاً: جمعه ۱۵ دی — ساعت ۱۰)'),
                        border: OutlineInputBorder())),
                const SizedBox(height: 8),
                TextField(
                    controller: pl,
                    decoration:       InputDecoration(
                        labelText: tr('مکان'), border: OutlineInputBorder())),
                const SizedBox(height: 8),
                TextField(
                    controller: de,
                    maxLines: 3,
                    decoration:       InputDecoration(
                        labelText: tr('توضیحات'), border: OutlineInputBorder())),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.campaign_rounded),
                        label: Text(busy ? tr('در حال ارسال…') : tr('اعلام به همه')),
                        onPressed: busy ? null : _publish,
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.repeat_rounded),
                      label:       Text(tr('انتشار مجدد')),
                      onPressed: busy || mine.isEmpty ? null : _repost,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
              Text(tr('رویدادهای اعلام‌شده'),
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (mine.isEmpty)
                Text(tr('هنوز رویدادی ثبت نکرده‌اید.'),
              style: TextStyle(color: Brand.textMuted, fontSize: 12))
        else
          for (final e in mine)
            Card(
              child: ListTile(
                title: Text('${e['ti'] ?? ''}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text('${e['wh'] ?? ''} ${e['pl'] ?? ''}',
                    style: const TextStyle(fontSize: 11)),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_rounded, color: Brand.coral),
                  onPressed: () => _delete(e),
                ),
              ),
            ),
      ],
    );
  }
}


// ═══════════════════════════════════════════════════════════════
// مغایرت‌های شجره‌نامه — گزارش‌های مصاحبهٔ کاربران، گروه‌بندی‌شده
// بر اساس هر شخص + شاخه‌های اطراف او + چه کسی چه چیزی گفته
// ═══════════════════════════════════════════════════════════════
class _TreeReportsTab extends StatefulWidget {
  const _TreeReportsTab();
  @override
  State<_TreeReportsTab> createState() => _TreeReportsTabState();
}

class _TreeReportsTabState extends State<_TreeReportsTab> {
  List<Map<String, dynamic>> reports = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list =
        await ChatService.syncLatest('tree_reports', 'treerep_cache', 'id');
    if (!mounted) return;
    setState(() {
      reports = list.where((m) => '${m['ty']}' == 'treerep').toList()
        ..sort((a, b) =>
            ((b['t'] ?? 0) as num).compareTo(((a['t'] ?? 0) as num)));
      loading = false;
    });
  }

  static String _fieldLabel(String f) {
    switch (f) {
      case 'f':
        return tr('نام پدر');
      case 'm':
        return tr('نام مادر');
      case 'pid':
        return tr('نام همسر');
      case 'alive':
        return tr('زنده/فوت');
      case 'surname':
        return tr('فامیلی');
      case 'children':
        return tr('فرزند');
      case 'siblings':
        return tr('خواهر/برادر');
      case 'name':
        return tr('نام');
    }
    return f;
  }

  String _titleOf(Map<String, dynamic> r) {
    final pid = '${r['pid'] ?? ''}';
    if (pid.isNotEmpty) {
      final p = AppData.instance.byId(pid);
      if (p != null && p.name.isNotEmpty) return p.name;
    }
    final pn = '${r['pname'] ?? ''}';
    if (pn.isNotEmpty) return pn;
    final role = '${r['role'] ?? ''}';
    if (role.isNotEmpty) return role;
    final an = '${r['anchorName'] ?? ''}';
    if (an.isNotEmpty) return an;
    return tr('نامشخص');
  }

  List<Map<String, dynamic>> _groups() {
    final g = <String, Map<String, dynamic>>{};
    for (final r in reports) {
      final pid = '${r['pid'] ?? ''}';
      final key = pid.isNotEmpty
          ? 'p:$pid'
          : 's:${r['anchorId'] ?? ''}:${r['field'] ?? ''}';
      final cur = g.putIfAbsent(key, () => <String, dynamic>{
            'key': key,
            'pid': pid,
            'title': _titleOf(r),
            'rows': <Map<String, dynamic>>[],
          });
      (cur['rows'] as List).add(r);
    }
    return g.values.toList();
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 132,
            child: Text(label,
                style: const TextStyle(color: Brand.textMuted, fontSize: 12)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  /// شاخه‌های اطراف شخص — برای شناسایی درست او
  Widget _contextCard(Person p) {
    final d = AppData.instance;
    String nm(Person? x) => x == null ? '—' : x.name;
    final f = p.fatherId.isNotEmpty ? d.byId(p.fatherId) : null;
    final m = p.motherId.isNotEmpty ? d.byId(p.motherId) : null;
    Person? sp;
    if (p.partnerId.isNotEmpty) sp = d.byId(p.partnerId);
    final kidIds = d.childrenIds(p.id);
    final sibIds = <String>{};
    if (f != null) sibIds.addAll(d.childrenIds(f.id));
    if (m != null) sibIds.addAll(d.childrenIds(m.id));
    sibIds.remove(p.id);
    Person? gff, gfm, gmf, gmm;
    if (f != null) {
      if (f.fatherId.isNotEmpty) gff = d.byId(f.fatherId);
      if (f.motherId.isNotEmpty) gfm = d.byId(f.motherId);
    }
    if (m != null) {
      if (m.fatherId.isNotEmpty) gmf = d.byId(m.fatherId);
      if (m.motherId.isNotEmpty) gmm = d.byId(m.motherId);
    }
    String namesOf(List<String> ids) {
      final out = <String>[];
      for (final id in ids.take(8)) {
        final x = d.byId(id);
        if (x != null) out.add(x.name);
      }
      return out.isEmpty ? '—' : out.join('، ');
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Brand.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Brand.gold.withOpacity(.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trf('شاخه‌های اطراف «{0}»', [p.name]),
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 6),
            _row(tr('پدر'), nm(f)),
            _row(tr('مادر'), nm(m)),
            _row(tr('همسر'),
                sp != null ? sp.name : (p.partnerName.isNotEmpty ? p.partnerName : '—')),
            _row(trf('فرزندان ({0})', [kidIds.length]), namesOf(kidIds)),
            _row(trf('خواهران و برادران ({0})', [sibIds.length]), namesOf(sibIds.toList())),
            _row(tr('پدربزرگ پدری'), nm(gff)),
            _row(tr('مادرزرگ پدری'), nm(gfm)),
            _row(tr('پدربزرگ مادری'), nm(gmf)),
            _row(tr('مادرزرگ مادری'), nm(gmm)),
          ],
        ),
      ),
    );
  }

  Widget _reportRow(Map<String, dynamic> r) {
    final kind = '${r['kind'] ?? ''}';
    final field = '${r['field'] ?? ''}';
    final treeV = '${r['treeValue'] ?? ''}';
    final userV = '${r['userValue'] ?? ''}';
    final rname = '${r['rname'] ?? ''}';
    final ts = ((r['t'] ?? r['ts'] ?? 0) as num).toInt();
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    final notes = (r['notes'] as List?)
            ?.map((e) => '$e')
            .toList() ??
        const <String>[];
    final isMismatch = kind == 'mismatch';
    final accent = isMismatch ? Brand.coral : Brand.teal;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accent.withOpacity(.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withOpacity(.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(isMismatch ? tr('⚠️ مغایرت') : tr('✏️ اسم جدید'),
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: accent)),
              const SizedBox(width: 8),
              Text(_fieldLabel(field),
                  style: const TextStyle(
                      fontSize: 12, color: Brand.textMuted)),
              const Spacer(),
              Text(FundRegistry.faJalaliDate(d),
                  style: const TextStyle(fontSize: 11, color: Brand.textMuted)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isMismatch
                ? trf('شجره‌نامه: {0}', [treeV.isEmpty ? '—' : treeV])
                : tr('در شجره نبوده ← پر شد'),
            style: const TextStyle(fontSize: 13),
          ),
          Text(trf('کاربر: {0}', [userV.isEmpty ? '—' : userV]),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          if (rname.isNotEmpty)
            Text(trf('گزارش‌دهنده: {0}', [rname]),
                style: const TextStyle(
                    fontSize: 11.5, color: Brand.textMuted)),
          for (final n in notes)
            Text('• $n',
                style: const TextStyle(
                    fontSize: 11.5, color: Brand.textMuted, height: 1.5)),
        ],
      ),
    );
  }

  Widget _groupCard(Map<String, dynamic> g) {
    final rows = (g['rows'] as List).cast<Map<String, dynamic>>();
    final pid = '${g['pid']}';
    final person =
        pid.isNotEmpty ? AppData.instance.byId(pid) : null;
    final reporters = <String>{};
    for (final r in rows) {
      final n = '${r['rname'] ?? ''}';
      if (n.isNotEmpty) reporters.add(n);
    }
    final title = '${g['title']}';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        leading: Icon(
            person != null ? Icons.person : Icons.person_add_alt,
            color: Brand.navy),
        title: Text(title,
            style:
                const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: Text(
            trf('{0} گزارش{1}', [rows.length, reporters.isEmpty ? '' : trf(' • {0} گزارش‌دهنده', [reporters.length])]),
            style: const TextStyle(fontSize: 11.5, color: Brand.textMuted)),
        children: [
          if (person != null) _contextCard(person),
          Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(children: [for (final r in rows) _reportRow(r)]),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final groups = _groups();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(
              trf('گزارش‌های مغایرت شجره‌نامه ({0} گزارش در {1} گروه)', [reports.length, groups.length]),
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 8),
          if (reports.isEmpty)
                  Padding(
              padding: EdgeInsets.all(20),
              child: Text(tr('هنوز گزارشی ثبت نشده است.'),
                  style: TextStyle(color: Brand.textMuted)),
            ),
          for (final g in groups) _groupCard(g),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
//  صفحهٔ پیشرفتهٔ «امنیت و حریم خصوصی» — همهٔ کنترل‌های امنیتی در یکجا
// ═══════════════════════════════════════════════════════════════════
class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() =>
      _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  late String mode;
  late int degree;
  late int womenMinGen;
  late bool hideProtectedWomen;
  late bool contactOn;
  late int contactDegree;
  late String chatWomanRule;
  late bool chatFemaleSameSexOpen;
  late bool inviteLimitOn;
  late int inviteDegree;
  bool busy = false;
  String msg = '';
  String syncMsg = '';

  final oldCtrl = TextEditingController();
  final newCtrl = TextEditingController();
  final new2Ctrl = TextEditingController();
  String passMsg = '';
  final blockedSearchCtrl = TextEditingController();
  String blockedQuery = '';

  static String _fa(int n) => '$n'
      .replaceAll('0', '۰')
      .replaceAll('1', '۱')
      .replaceAll('2', '۲')
      .replaceAll('3', '۳')
      .replaceAll('4', '۴')
      .replaceAll('5', '۵')
      .replaceAll('6', '۶')
      .replaceAll('7', '۷')
      .replaceAll('8', '۸')
      .replaceAll('9', '۹');

  @override
  void initState() {
    super.initState();
    final s = SecuritySettings.I;
    mode = s.mode;
    degree = s.degree;
    womenMinGen = s.womenMinGen;
    hideProtectedWomen = s.hideProtectedWomen;
    contactOn = s.contactLimitOn;
    contactDegree = s.contactDegree;
    chatWomanRule = s.chatWomanRule;
    chatFemaleSameSexOpen = s.chatFemaleSameSexOpen;
    inviteLimitOn = s.inviteLimitOn;
    inviteDegree = s.inviteDegree;
  }

  @override
  void dispose() {
    oldCtrl.dispose();
    newCtrl.dispose();
    new2Ctrl.dispose();
    super.dispose();
  }

  Future<void> _savePrivacy() async {
    setState(() => busy = true);
    final s = SecuritySettings.I;
    s.mode = mode;
    s.degree = degree;
    s.womenMinGen = womenMinGen;
    s.hideProtectedWomen = hideProtectedWomen;
    s.contactLimitOn = contactOn;
    s.contactDegree = contactDegree;
    s.chatWomanRule = chatWomanRule;
    s.chatFemaleSameSexOpen = chatFemaleSameSexOpen;
    s.inviteLimitOn = inviteLimitOn;
    s.inviteDegree = inviteDegree;
    final ok = await SecuritySettings.publish();
    if (!mounted) return;
    setState(() {
      busy = false;
      msg = ok
          ? tr('منتشر شد ✓ — روی همهٔ دستگاه‌ها اعمال می‌شود')
          : tr('ذخیرهٔ محلی شد؛ انتشار ناموفق بود (اتصال اینترنت را چک کنید)');
    });
  }

  Widget _degreeChips(int value, void Function(int) onSelect) {
    const options = [0, 1, 2, 3, 4, 5, 6, 8, 10];
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        for (final d in options)
          ChoiceChip(
            label: Text(d == 0 ? tr('بدون محدودیت') : trf('درجهٔ {0}', [_fa(d)]),
                style: const TextStyle(fontSize: 12)),
            selected: value == d,
            selectedColor: const Color(0xFFDCEBF7),
            onSelected: (_) => setState(() => onSelect(d)),
          ),
      ],
    );
  }

  String get _preview {
    if (degree <= 0) {
      return tr('بدون محدودیت: جزئیات پروفایل و توضیحاتِ همه برای همه قابل مشاهده است.');
    }
    if (mode == 'women') {
      return tr('پروفایل، توضیحات و جزئیات خانم‌ها فقط برای بستگان درجهٔ ') +
          trf('{0} و نزدیک‌تر (به‌علاوهٔ مدیر و شورا) نمایش داده می‌شود؛ ', [_fa(degree)]) +
          tr('اطلاعات مردان برای همهٔ کاربران قابل مشاهده است.');
    }
    return tr('پروفایل و توضیحاتِ همه (زن و مرد) فقط برای بستگان درجهٔ ') +
        trf('{0} و نزدیک‌تر نمایش داده می‌شود (رفتار کلاسیک).', [_fa(degree)]);
  }

  @override
  Widget build(BuildContext context) {
    final blockedAll = Blocklist.devices.toList()..sort();
    final bq = blockedQuery.trim().toLowerCase();
    final blocked = bq.isEmpty
        ? blockedAll
        : blockedAll.where((d) => d.toLowerCase().contains(bq)).toList();
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        title:       Text(tr('🔐 امنیت و حریم خصوصی')),
      ),
      backgroundColor: const Color(0xFFF4F1EC),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // ── ۱) محدودیت دیدن پروفایل و اطلاعات ──
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                        Text(tr('محدودیت دیدن پروفایل و اطلاعات'),
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 4),
                        Text(
                      tr('این محدودیت تعیین می‌کند جزئیات پروفایل و «توضیحات» هر فرد برای چه کسی نمایش داده شود.'),
                      style: TextStyle(fontSize: 11, color: Colors.black54)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 7,
                    children: [
                      ChoiceChip(
                        label:       Text(tr('فقط خانم‌ها (پیش‌فرض)'),
                            style: TextStyle(fontSize: 12)),
                        selected: mode == 'women',
                        selectedColor: const Color(0xFFDCEBF7),
                        onSelected: (_) => setState(() => mode = 'women'),
                      ),
                      ChoiceChip(
                        label:       Text(tr('همه — زن و مرد (کلاسیک)'),
                            style: TextStyle(fontSize: 12)),
                        selected: mode == 'all',
                        selectedColor: const Color(0xFFDCEBF7),
                        onSelected: (_) => setState(() => mode = 'all'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _degreeChips(degree, (d) => degree = d),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: const Color(0xFFF4F1EC),
                        borderRadius: BorderRadius.circular(10)),
                    child: Text(_preview,
                        style: const TextStyle(fontSize: 11.5, height: 1.8)),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Brand.navy),
                      icon: busy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.cloud_upload_rounded, size: 16),
                      label:       Text(tr('ذخیره و انتشار برای همه')),
                      onPressed: busy ? null : _savePrivacy,
                    ),
                  ),
                  if (msg.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(msg,
                        style:
                            const TextStyle(fontSize: 11.5, color: Brand.teal)),
                  ],
                ],
              ),
            ),
          ),
          // ── ۲) شماره تلفن و نشانی ──
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                        Text(tr('شماره تلفن و نشانی'),
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13.5)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title:       Text(tr('فقط تا درجهٔ مشخص نمایش داده شود'),
                        style: TextStyle(fontSize: 12.5)),
                    subtitle:       Text(
                        tr('خاموش = شماره و نشانی برای همهٔ کاربران قابل مشاهده است'),
                        style: TextStyle(fontSize: 10.5)),
                    value: contactOn,
                    onChanged: (v) => setState(() => contactOn = v),
                  ),
                  if (contactOn)
                    _degreeChips(contactDegree, (d) => contactDegree = d),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.save_rounded, size: 16),
                      label:       Text(tr('ذخیره و انتشار')),
                      onPressed: busy ? null : _savePrivacy,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // ── ۲.۱) محدودیت بانوان زنده نسل جدید (نسل ۱۲ و ۱۳ به بالا) ──
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                        Text(tr('حفاظت بانوان نسل‌های زنده جدید'),
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 6),
                        Text(
                    tr('بانوان متوفی و نسل‌های قدیمی‌تر (قبل از نسل انتخابی) در مقایسه نسبت‌ها و جستجو نمایش داده می‌شوند.'),
                    style: TextStyle(fontSize: 11, color: Brand.textMuted, height: 1.6),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final g in const [10, 11, 12, 13, 14])
                        ChoiceChip(
                          label: Text(trf('از نسل {0} به بالا', [_fa(g)]), style: const TextStyle(fontSize: 12)),
                          selected: womenMinGen == g,
                          selectedColor: const Color(0xFFDCEBF7),
                          onSelected: (_) => setState(() => womenMinGen = g),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title:       Text(tr('مخفی‌سازی کامل برای فراتر از درجه مجاز'),
                        style: TextStyle(fontSize: 12.5)),
                    subtitle:       Text(
                        tr('حتی عنوان «بانوی خانواده» نمایش داده نمی‌شود و باز کردن پروفایل مسدود می‌شود'),
                        style: TextStyle(fontSize: 10.5)),
                    value: hideProtectedWomen,
                    onChanged: (v) => setState(() => hideProtectedWomen = v),
                  ),
                  const Divider(),
                        Text(tr('محدودیت گفتگوی مستقیم (DM) بانوان'),
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      ChoiceChip(
                        label:       Text(tr('فقط محارم (پسرعمو مسدود)'), style: TextStyle(fontSize: 11.5)),
                        selected: chatWomanRule == 'mahram',
                        selectedColor: const Color(0xFFD7EFEA),
                        onSelected: (_) => setState(() => chatWomanRule = 'mahram'),
                      ),
                      ChoiceChip(
                        label:       Text(tr('تا پسرعمو/دخترعمو'), style: TextStyle(fontSize: 11.5)),
                        selected: chatWomanRule == 'cousins',
                        selectedColor: const Color(0xFFDCEBF7),
                        onSelected: (_) => setState(() => chatWomanRule = 'cousins'),
                      ),
                      ChoiceChip(
                        label:       Text(tr('آزاد'), style: TextStyle(fontSize: 11.5)),
                        selected: chatWomanRule == 'open',
                        selectedColor: const Color(0xFFFFE6D6),
                        onSelected: (_) => setState(() => chatWomanRule = 'open'),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title:       Text(tr('گفتگوی هم‌جنس (خانم با خانم) آزاد باشد'),
                        style: TextStyle(fontSize: 12)),
                    value: chatFemaleSameSexOpen,
                    onChanged: (v) => setState(() => chatFemaleSameSexOpen = v),
                  ),
                  const Divider(),
                        Text(tr('محدودیت صدور کد دعوت'),
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title:       Text(tr('فقط اطرافیان نزدیک بتوانند برای هم کد دعوت بسازند'),
                        style: TextStyle(fontSize: 12)),
                    value: inviteLimitOn,
                    onChanged: (v) => setState(() => inviteLimitOn = v),
                  ),
                  if (inviteLimitOn)
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final opt in       [
                          [2, tr('فقط خانواده (درجه ۲)')],
                          [3, tr('تا عمو/عمه/دایی/خاله')],
                          [4, tr('تا عموزاده (پیش‌فرض)')],
                        ])
                          ChoiceChip(
                            label: Text(opt[1] as String, style: const TextStyle(fontSize: 11.5)),
                            selected: inviteDegree == opt[0],
                            selectedColor: const Color(0xFFDCEBF7),
                            onSelected: (_) => setState(() => inviteDegree = opt[0] as int),
                          ),
                      ],
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.publish_rounded, size: 17),
                      label:       Text(tr('ذخیره و اعمال فوری روی سرور و همهٔ دستگاه‌ها')),
                      onPressed: busy ? null : _savePrivacy,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // ── ۲.۲) تغییر رمز عبور پنل مدیریت ──
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                        Text(tr('تغییر رمز ورود به پنل مدیریت'),
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: newCtrl,
                    obscureText: true,
                    textDirection: TextDirection.ltr,
                    decoration:       InputDecoration(
                      labelText: tr('رمز جدید (حداقل ۸ کاراکتر)'),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: new2Ctrl,
                    obscureText: true,
                    textDirection: TextDirection.ltr,
                    decoration:       InputDecoration(
                      labelText: tr('تکرار رمز جدید'),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (passMsg.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(passMsg, style: const TextStyle(fontSize: 11.5, color: Brand.teal)),
                  ],
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.password_rounded, size: 17),
                      label:       Text(tr('به‌روزرسانی رمز مدیریت روی سرور')),
                      onPressed: () async {
                        final p1 = newCtrl.text;
                        final p2 = new2Ctrl.text;
                        if (p1.length < 8) {
                          setState(() => passMsg = tr('رمز باید حداقل ۸ کاراکتر باشد.'));
                          return;
                        }
                        if (p1 != p2) {
                          setState(() => passMsg = tr('رمز جدید و تکرار آن یکسان نیستند.'));
                          return;
                        }
                        final apiBase = ChatBackendConfig.resolvedApiBase();
                        final prefs = await SharedPreferences.getInstance();
                        final tok = prefs.getString('admin_email_token') ?? '';
                        if (apiBase == null || tok.isEmpty) {
                          setState(() => passMsg = tr('ابتدا با نشست معتبر مدیر وارد شوید.'));
                          return;
                        }
                        try {
                          final resp = await Net.client.post(
                            Uri.parse('$apiBase/admin/auth/change-password'),
                            headers: {'Content-Type': 'application/json', 'x-admin-token': tok},
                            body: jsonEncode({'new_password': p1, 'token': tok}),
                          ).timeout(const Duration(seconds: 12));
                          if (resp.statusCode == 200) {
                            newCtrl.clear();
                            new2Ctrl.clear();
                            if (mounted) setState(() => passMsg = tr('رمز عبور مدیریت با موفقیت تغییر یافت ✓'));
                          } else {
                            if (mounted) setState(() => passMsg = tr('تغییر رمز ناموفق بود (نشست نامعتبر).'));
                          }
                        } catch (_) {
                          if (mounted) setState(() => passMsg = tr('خطا در ارتباط با سرور.'));
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          // ── ۳) امنیت ورود مدیر (ایمیل + اثر انگشت) ──
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children:       [
                  Icon(Icons.verified_user_rounded, color: Brand.teal, size: 22),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('ورود به پنل مدیریت منحصراً با تأیید ایمیل ') +
                      tr('reza.ahmadi.baneh@gmail.com انجام می‌شود و پس از نخستین تأیید، ') +
                      tr('اثر انگشت برای ورود سریع فعال می‌ماند.'),
                      style: TextStyle(fontSize: 11.5, height: 1.7, color: Colors.black87),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // ── ۴) دستگاه‌ها و نشست‌ها ──
          Card(
            child: Column(
              children: [
                ListTile(
                  leading:
                      const Icon(Icons.security_rounded, color: Brand.teal),
                  title:       Text(tr('نشست‌های فعال سرور (چنددستگاهی)'),
                      style: TextStyle(fontSize: 13)),
                  subtitle:       Text(
                      tr('مشاهده و ابطال ورودهای هم‌زمان از دیتابیس سرور'),
                      style: TextStyle(fontSize: 10.5)),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ServerAdminSessionsScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading:
                      const Icon(Icons.phonelink_lock_rounded, color: Brand.navy),
                  title:       Text(tr('نشست‌های فعال (محلی/گزارش)'),
                      style: TextStyle(fontSize: 13)),
                  subtitle:       Text(tr('ورودها و دستگاه‌های متصل'),
                      style: TextStyle(fontSize: 10.5)),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const SessionsScreen())),
                ),
                const Divider(height: 1),
                ExpansionTile(
                  leading:
                      const Icon(Icons.block_rounded, color: Color(0xFFE53935)),
                  title: Text(trf('دستگاه‌های مسدودشده ({0})', [_fa(blocked.length)]),
                      style: const TextStyle(fontSize: 13)),
                  subtitle:       Text(
                      tr('مسدودسازی از «جزئیات دستگاه» در نشست‌ها انجام می‌شود؛ اینجا آزاد می‌شود.'),
                      style: TextStyle(fontSize: 10.5)),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                      child: TextField(
                        controller: blockedSearchCtrl,
                        decoration: InputDecoration(
                          hintText: tr('جستجو در دستگاه‌های مسدودشده…'),
                          prefixIcon: const Icon(Icons.search_rounded),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                        onChanged: (v) => setState(() => blockedQuery = v),
                      ),
                    ),
                    if (blocked.isEmpty)
                            Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(tr('دستگاه مسدودشده‌ای وجود ندارد.'),
                            style:
                                TextStyle(fontSize: 12, color: Colors.black54)),
                      ),
                    for (final d in blocked)
                      ListTile(
                        dense: true,
                        title: Text(d,
                            style: const TextStyle(
                                fontSize: 12, fontFamily: 'monospace')),
                        trailing: TextButton(
                          child:       Text(tr('آزادسازی'),
                              style: TextStyle(fontSize: 12)),
                          onPressed: () async {
                            await Blocklist.unblock(d);
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextButton.icon(
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label:       Text(tr('به‌روزرسانی فهرست'),
                            style: TextStyle(fontSize: 12)),
                        onPressed: () async {
                          await Blocklist.load();
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // ── ۵) وضعیت همگام‌سازی ──
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                        Text(tr('همگام‌سازی تنظیمات امنیتی'),
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 4),
                  Text(SecuritySettings.statusText,
                      style: const TextStyle(
                          fontSize: 11.5, color: Brand.textMuted)),
                  if (syncMsg.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(syncMsg,
                        style:
                            const TextStyle(fontSize: 11.5, color: Brand.teal)),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.cloud_download_rounded,
                              size: 16),
                          label:       Text(tr('دریافت از سرور'),
                              style: TextStyle(fontSize: 12)),
                          onPressed: () async {
                            await SecuritySettings.load();
                            if (!mounted) return;
                            setState(() {
                              mode = SecuritySettings.I.mode;
                              degree = SecuritySettings.I.degree;
                              womenMinGen = SecuritySettings.I.womenMinGen;
                              hideProtectedWomen = SecuritySettings.I.hideProtectedWomen;
                              contactOn = SecuritySettings.I.contactLimitOn;
                              contactDegree = SecuritySettings.I.contactDegree;
                              chatWomanRule = SecuritySettings.I.chatWomanRule;
                              chatFemaleSameSexOpen = SecuritySettings.I.chatFemaleSameSexOpen;
                              inviteLimitOn = SecuritySettings.I.inviteLimitOn;
                              inviteDegree = SecuritySettings.I.inviteDegree;
                              syncMsg = tr('تنظیمات از سرور دریافت شد ✓');
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon:
                              const Icon(Icons.publish_rounded, size: 16),
                          label:       Text(tr('انتشار دوباره'),
                              style: TextStyle(fontSize: 12)),
                          onPressed: () async {
                            final ok = await SecuritySettings.publish();
                            if (!mounted) return;
                            setState(() => syncMsg = ok
                                ? tr('منتشر شد ✓')
                                : tr('انتشار ناموفق بود'));
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}


class _ChannelRequestsTab extends StatefulWidget {
  const _ChannelRequestsTab();

  @override
  State<_ChannelRequestsTab> createState() => _ChannelRequestsTabState();
}

class _ChannelRequestsTabState extends State<_ChannelRequestsTab> {
  bool _loading = true;
  List<ChannelRequestItem> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      await ChannelRegistry.load();
      await ChannelRequestStore.load();
      _items = ChannelRequestStore.activeForAdmin();
      adminChannelReqCount.value = _items.where((x) => !x.done).length;
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final shell = context.findAncestorStateOfType<_AdminShellState>();
    return RefreshIndicator(
      onRefresh: _load,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(24),
                  children:       [
                    SizedBox(height: 60),
                    Icon(Icons.verified_rounded,
                        size: 56, color: Brand.teal),
                    SizedBox(height: 12),
                    Text(
                      tr('درخواست بازِ ساخت کانال طایفه‌ای وجود ندارد'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Brand.navy,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      tr('هر کاربری که هنوز کانال طایفه‌ای و شورا نداشته باشد و در بخش گفتگو درخواست بفرستد، اینجا نمایش داده می‌شود. پس از ساخت کانال، درخواست به‌صورت خودکار بسته می‌شود.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Brand.textMuted,
                        height: 1.6,
                      ),
                    ),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                  itemCount: _items.length,
                  itemBuilder: (_, idx) {
                    final item = _items[idx];
                    final stateColor = item.done
                        ? const Color(0xFF15803D)
                        : (item.seen
                            ? const Color(0xFFD97706)
                            : const Color(0xFFDC2626));
                    final stateLabel = item.done
                        ? tr('انجام شد')
                        : (item.seen ? tr('در انتظار اقدام') : tr('جدید'));
                    final dt = item.ts > 0
                        ? ServerClock.tehranDateTime(item.ts)
                        : null;
                    final timeStr = dt == null
                        ? ''
                        : '${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')} '
                            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                    final person = AppData.instance.byId(item.uid);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: stateColor.withOpacity(0.28)),
                      ),
                      child: ExpansionTile(
                        initiallyExpanded: !item.seen && !item.done,
                        onExpansionChanged: (open) {
                          if (open && !item.seen) {
                            ChannelRequestStore.markSeen(item.id).then((_) {
                              if (mounted) {
                                setState(() {
                                  _items = ChannelRequestStore.activeForAdmin();
                                });
                              }
                            });
                          }
                        },
                        leading: CircleAvatar(
                          backgroundColor: stateColor.withOpacity(0.12),
                          child: Icon(Icons.campaign_rounded,
                              color: stateColor, size: 20),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.name.isNotEmpty
                                    ? item.name
                                    : (person?.displayName ?? item.uid),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: stateColor.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                stateLabel,
                                style: TextStyle(
                                  color: stateColor,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          '${item.branch.isNotEmpty ? 'شاخه: ${item.branch} · ' : ''}' +
                          trf('کد: {0}', [item.uid]) +
                          '${timeStr.isNotEmpty ? ' · $timeStr' : ''}',
                          style: const TextStyle(
                            fontSize: 11.2,
                            color: Brand.textMuted,
                          ),
                        ),
                        childrenPadding:
                            const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (item.note.isNotEmpty) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF4F7F8),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                item.note,
                                style: const TextStyle(
                                    fontSize: 12.2, height: 1.6),
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (person != null)
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.person_outline_rounded,
                                      size: 16),
                                  label:       Text(tr('مشاهده پروفایل'),
                                      style: TextStyle(fontSize: 11.5)),
                                  onPressed: () => openView(
                                    context,
                                    PersonScreen(personId: item.uid),
                                  ),
                                ),
                              OutlinedButton.icon(
                                icon: const Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 16),
                                label:       Text(tr('پیام به کاربر'),
                                    style: TextStyle(fontSize: 11.5)),
                                onPressed: () => openView(
                                  context,
                                  ChatScreen(dmPerson: item.uid),
                                ),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.add_circle_outline,
                                    size: 16),
                                label:       Text(tr('رفتن به ساخت کانال'),
                                    style: TextStyle(fontSize: 11.5)),
                                onPressed: () => shell?.openSection(2, 2),
                              ),
                              if (!item.done)
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF15803D),
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(Icons.check_rounded,
                                      size: 16),
                                  label:       Text(tr('انجام شد'),
                                      style: TextStyle(fontSize: 11.5)),
                                  onPressed: () async {
                                    final ok =
                                        await ChannelRequestStore.markDone(item);
                                    if (!mounted) return;
                                    if (ok) {
                                      setState(() {
                                        _items = ChannelRequestStore
                                            .activeForAdmin();
                                        adminChannelReqCount.value = _items
                                            .where((x) => !x.done)
                                            .length;
                                      });
                                    }
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          ok
                                              ? tr('وضعیت درخواست ثبت و به کاربر اطلاع داده شد ✓')
                                              : tr('ثبت وضعیت انجام نشد.'),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}

class _SoraniCorrectionsTab extends StatefulWidget {
  const _SoraniCorrectionsTab();
  @override
  State<_SoraniCorrectionsTab> createState() => _SoraniCorrectionsTabState();
}

class _SoraniCorrectionsTabState extends State<_SoraniCorrectionsTab> {
  final _qCtrl = TextEditingController();
  final _cCtrl = TextEditingController();

  @override
  void dispose() {
    _qCtrl.dispose();
    _cCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final w = _qCtrl.text.trim();
    final c = _cCtrl.text.trim();
    if (w.isEmpty || c.isEmpty) return;
    await saveSoraniCorrection(w, c);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('تصحیح ذخیره شد'))));
  }

  @override
  Widget build(BuildContext context) {
    final word = soraniNormWord(_qCtrl.text);
    final current = word.isEmpty ? '' : soraniConvert(word);
    final existing = kSoraniOverrides[word];
    final keys = kSoraniOverrides.keys.toList()..sort();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(tr('واژه (املای فارسی/فعلی)')),
        const SizedBox(height: 6),
        TextField(
          controller: _qCtrl,
          decoration: InputDecoration(
            hintText: tr('واژه را بنویسید'),
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (current.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${tr('نمایش فعلی')}: $current'),
          if (existing != null && existing.isNotEmpty)
            Text('${tr('تصحیح ثبت‌شده')}: $existing'),
        ],
        const SizedBox(height: 10),
        Text(tr('املای درست کردی')),
        const SizedBox(height: 6),
        TextField(
          controller: _cCtrl,
          decoration: InputDecoration(
            hintText: tr('املای درست را بنویسید'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        ElevatedButton.icon(
          icon: const Icon(Icons.save_rounded),
          label: Text(tr('ثبت تصحیح')),
          onPressed: _save,
        ),
        const SizedBox(height: 8),
        Text(
          tr('تصحیح در موتور اعمال می‌شود و در برنامه نمایش داده می‌شود؛ برای تازه‌شدن نمایهٔ جستجو یک‌بار برنامه را باز کنید.'),
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const Divider(height: 24),
        Text(tr('تصحیحات ثبت‌شده'),
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        if (keys.isEmpty) Text(tr('هنوز تصحیحی ثبت نشده است')),
        for (final k in keys)
          ListTile(
            dense: true,
            title: Text(k),
            subtitle: Text(kSoraniOverrides[k] ?? ''),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                await deleteSoraniCorrection(k);
                if (!mounted) return;
                setState(() {});
              },
            ),
          ),
      ],
    );
  }
}
