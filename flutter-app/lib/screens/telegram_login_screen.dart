import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../chat_transport.dart';

import '../data.dart';
import '../i18n.dart';
import '../session.dart';
import '../sessions.dart';
import '../telegram_auth.dart';

/// صفحهٔ ورود با تلگرام: شماره وارد می‌شود، کاربر به ربات هدایت می‌شود و
/// پس از اشتراک شماره از طریق لینک بازگشتی (ربات) مقایسه و ورود انجام می‌شود.
/// پیش از رفتن به تلگرام وجود شماره در شجره‌نامه بررسی می‌شود؛ اگر نباشد،
/// کاربر مستقیم برای «ثبت شماره» به مدیر در ربات وصل می‌شود.
class TelegramLoginScreen extends StatefulWidget {
  const TelegramLoginScreen({super.key});

  @override
  State<TelegramLoginScreen> createState() => _TelegramLoginScreenState();
}

class _TelegramLoginScreenState extends State<TelegramLoginScreen> {
  final ccCtrl = TextEditingController();
  final ctrl = TextEditingController();
  StreamSubscription<Uri>? _linkSub;
  bool _busy = false;
  bool _waiting = false;
  bool _handling = false;
  String _message = '';
  bool _notInTree = false;
  bool _showQr = false;
  String _canonicalForAdmin = '';
  Timer? _donePoll;
  Timer? _linkPoll;
  String _waitingToken = '';

  @override
  void initState() {
    super.initState();
    unawaited(ChatThemeStore.load());
    tgLoginScreenActive = true;
    final stream = telegramReturnStream();
    _linkSub = stream?.listen(_onLink, onError: (_) {});
  }

  @override
  void dispose() {
    tgLoginScreenActive = false;
    _donePoll?.cancel();
    _linkPoll?.cancel();
    _linkSub?.cancel();
    ccCtrl.dispose();
    ctrl.dispose();
    super.dispose();
  }

  Future<void> _onLink(Uri uri) async {
    if (_handling || !mounted) return;
    _handling = true;
    _linkPoll?.cancel();
    setState(() => _busy = true);
    TgLoginOutcome outcome;
    try {
      outcome = await handleTelegramReturnUri(uri) ??
          const TgLoginOutcome(TgLoginOutcomeType.expired);
    } catch (_) {
      outcome = const TgLoginOutcome(TgLoginOutcomeType.offline);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _handling = false;
    if (outcome.type == TgLoginOutcomeType.success) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _waiting = false;
      _message = tgOutcomeMessage(outcome);
    });
  }

  void _onInputChanged() {
    if (_notInTree || _message.isNotEmpty) {
      setState(() {
        _notInTree = false;
        _canonicalForAdmin = '';
        _message = '';
      });
    }
  }

  /// آیا این شماره (به فرم بین‌المللی کانونی) در شجره‌نامه ثبت شده است؟
  /// داده معمولاً هنگام نمایش درگاه آماده است؛ اگر نباشد عبور می‌کنیم و
  /// مرجع نهایی همان بررسی سرور می‌ماند.
  bool _phoneInTree(String canonicalIntl) {
    try {
      for (final p in AppData.instance.persons.values) {
        if (p.mobile.isEmpty) continue;
        if (canonicalPhoneFromRaw(p.mobile) == canonicalIntl) return true;
      }
    } catch (_) {
      return true;
    }
    return false;
  }

  /// هویت بصری صفحه (ساده و سبک، به‌سبک تلگرام): پس‌زمینه با دارک‌مد کاربر
  /// می‌خواند و رنگ اصلی دکمهٔ «بعدی» آبی تلگرام است.
  // آبی رسمی تلگرام
  static const Color _tgBlue = Color(0xFF229ED9);
  static const Color _tgBlueLight = Color(0xFF2AABEE);

  /// نام کشور فعلی بر اساس پیش‌شماره (پیش‌فرض: ایران).
  String _countryName() => ccCtrl.text.trim() == '964'
      ? tr('عراق')
      : tr('ایران');

  /// «ورود با کد QR»: یک توکن تازه ساخته و QR لینک شروع ربات با همان توکن
  /// نشان داده می‌شود؛ اسکن با تلگرام گوشی دیگر و تأیید در ربات، ورود را
  /// کامل می‌کند (در وب، نظرسنج سیگنال اتمام مثل جریان معمولی کار می‌کند).
  void _qrLogin() {
    if (_busy || _waiting) return;
    final tok = newTelegramToken();
    setState(() {
      _showQr = true;
      _waiting = true;
      _waitingToken = tok;
      _message = '';
    });
    unawaited(saveTgPending(token: tok, phone: ''));
    _startDonePoll(tok);
    _startLinkPoll(tok);
  }

  /// بازکردن دوبارهٔ تلگرام از حالت انتظار (نیتیو: برنامهٔ تلگرام).
  Future<void> _openTelegramExternal() async {
    if (_waitingToken.isEmpty) return;
    try {
      await launchUrl(
        Uri.parse(telegramBotStartUrl(_waitingToken)),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
  }

  Future<void> _pickCountry() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  tr('انتخاب کشور'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            ListTile(
              leading: const Text('🇮🇷', style: TextStyle(fontSize: 26)),
              title: Text(tr('ایران')),
              trailing: const Text(
                '+98',
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              onTap: () => Navigator.of(ctx).pop('98'),
            ),
            ListTile(
              leading: const Text('🇮🇶', style: TextStyle(fontSize: 26)),
              title: Text(tr('عراق')),
              trailing: const Text(
                '+964',
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              onTap: () => Navigator.of(ctx).pop('964'),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        ccCtrl.text = picked;
        _notInTree = false;
        _canonicalForAdmin = '';
        _message = '';
      });
    }
  }

  Future<void> _openAdminContact() async {
    if (_canonicalForAdmin.isEmpty) return;
    try {
      await launchUrl(
        Uri.parse(telegramAdminContactUrl(_canonicalForAdmin)),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
  }

  Future<void> _start() async {
    if (_busy || _waiting) return;
    setState(() {
      _busy = true;
      _message = '';
      _notInTree = false;
      _canonicalForAdmin = '';
    });
    if (await Sessions.deviceBlocked()) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message =
            tr('این دستگاه توسط مدیر مسدود شده است و امکان ورود ندارد.');
      });
      return;
    }
    final canonical = canonicalPhoneIntl(
      ccDigits: ccCtrl.text,
      nationalDigits: ctrl.text,
    );
    if (canonical == null) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = tr('شماره موبایل معتبر نیست.');
      });
      return;
    }
    if (!_phoneInTree(canonical)) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notInTree = true;
        _canonicalForAdmin = canonical;
        _message =
            tr('شماره‌ی شما در شجره‌نامه ثبت نشده — با مدیر تماس بگیرید');
      });
      return;
    }
    final token = newTelegramToken();
    _waitingToken = token;
    tgClearLoginDone();
    // نشست در انتظار قبل از باز کردن تلگرام ذخیره می‌شود تا اگر پروسس
    // برنامه هنگام بودن تلگرام در پیش‌زمینه کشته شد، لینک برگشتی ربات
    // همیشه نشست تازه داشته باشد؛ باز کردن تلگرام بلافاصله بعد از آن است
    // و هنوز در همان زنجیرهٔ لمس کاربر انجام می‌شود.
    await saveTgPending(token: token, phone: canonical);
    final launchFuture = launchUrl(
      Uri.parse(telegramBotStartUrl(token)),
      mode: LaunchMode.externalApplication,
    );
    if (!mounted) return;
    setState(() {
      _waiting = true;
      _showQr = false;
    });
    _startDonePoll(token);
    _startLinkPoll(token);
    bool launched = false;
    try {
      launched = await launchFuture;
    } catch (_) {
      launched = false;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!launched) {
      _donePoll?.cancel();
      await clearTgPending();
      if (!mounted) return;
      setState(() {
        _waiting = false;
        _message = tr('باز کردن تلگرام ممکن نشد. دوباره تلاش کنید.');
      });
    }
  }

  Future<void> _cancelWaiting() async {
    _donePoll?.cancel();
    _linkPoll?.cancel();
    await clearTgPending();
    if (!mounted) return;
    setState(() {
      _waiting = false;
      _showQr = false;
      _message = '';
    });
  }

  /// نظرسنجی «بازگشت خودکار به مبدأ»: ربات پس از رسیدن شماره، آن را روی
  /// سرور ثبت می‌کند؛ اپِ در حالت انتظار متوجه شده و خودش ورود را کامل
  /// می‌کند و کاربر نیازی به دکمهٔ «تأیید و ادامه» در ربات ندارد.
  void _startLinkPoll(String token) {
    _linkPoll?.cancel();
    _linkPoll = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_checkLinkedPhone(token));
    });
  }

  Future<void> _checkLinkedPhone(String token) async {
    if (!mounted || !_waiting || _handling) return;
    final phone = await fetchTelegramLinkedPhone(token);
    if (phone == null || !mounted || !_waiting || _handling) return;
    _handling = true;
    _linkPoll?.cancel();
    TgLoginOutcome outcome;
    try {
      outcome = await verifyTelegramPhoneOnServer(phone);
    } catch (_) {
      outcome = const TgLoginOutcome(TgLoginOutcomeType.offline);
    }
    if (outcome.type == TgLoginOutcomeType.success) {
      await establishTelegramSession(outcome.personId, outcome.token,
          deviceCredential: outcome.deviceCredential, phoneIntl: phone);
      tgSignalLoginDone(token);
    }
    if (!mounted) return;
    _handling = false;
    if (outcome.type == TgLoginOutcomeType.success) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _waiting = false;
      _message = tgOutcomeMessage(outcome);
    });
  }

  /// در وب، لینک بازگشت ربات در تب دیگری (Custom Tab) باز می‌شود و نشست
  /// آنجا ساخته می‌شود؛ این تب با نظرسنجی سیگنال localStorage متوجه
  /// می‌شود و خودش وارد برنامه می‌شود تا کاربر در همان تب مبدأ بماند.
  void _startDonePoll(String token) {
    _donePoll?.cancel();
    if (!kIsWeb) return;
    _donePoll = Timer.periodic(const Duration(milliseconds: 1500),
        (_) => _checkDoneElsewhere(token));
  }

  Future<void> _checkDoneElsewhere(String token) async {
    if (!mounted || !_waiting || _handling) return;
    if (tgReadLoginDone() != token) return;
    _handling = true;
    _donePoll?.cancel();
    try {
      // کش SharedPreferences این تب کهنه است (نشست در تب دیگر نوشته شده)؛
      // اول تازه‌اش می‌کنیم تا هنگام خواندن چیزی پاک نشود.
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await Session.load();
    } catch (_) {}
    _handling = false;
    if (!mounted) return;
    if (Session.myId.isNotEmpty) {
      tgClearLoginDone();
      Navigator.of(context).pop(true);
    } else if (_waiting) {
      _startDonePoll(token);
    }
  }

  /// دکمهٔ جایگزین روی وب، اگر بازشدن خودکار تلگرام مسدود شده باشد:
  /// لینک ربات را در همین تب باز می‌کند.
  Future<void> _reopenBot() async {
    if (_waitingToken.isEmpty) return;
    try {
      await launchUrl(
        Uri.parse(telegramBotStartUrl(_waitingToken)),
        mode: LaunchMode.inAppWebView,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    // ظاهر ساده و سبک به‌سبک تلگرام: ستون باریک وسط صفحه، عنوان، ردیف کشور،
    // پیش‌شماره + شماره با خط زیر (فعال: آبی)، دکمهٔ بزرگ «بعدی» و لینک QR.
    // پس‌زمینه با دارک‌مد چت کاربر هماهنگ می‌شود.
    return ValueListenableBuilder<bool>(
      valueListenable: ChatThemeStore.darkMode,
      builder: (context, dark, _) {
        final bg = dark ? const Color(0xFF17212B) : Colors.white;
        final fg = dark ? const Color(0xFFF5F5F5) : const Color(0xFF222222);
        final muted =
            dark ? const Color(0xFF8A9BA8) : const Color(0xFF8E8E8E);
        final line =
            dark ? const Color(0xFF2B3945) : const Color(0xFFDBDBDB);
        const errColor = Color(0xFFE53935);

        InputDecoration underline(String? hint) => InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(
                color: muted.withOpacity(0.65),
                fontSize: 16,
                letterSpacing: 1.2,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: line),
              ),
              focusedBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: _tgBlue, width: 2),
              ),
              border: UnderlineInputBorder(
                borderSide: BorderSide(color: line),
              ),
            );

        final nextBtnStyle = ElevatedButton.styleFrom(
          backgroundColor: _tgBlue,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(50),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        );

        Widget header(String title, String subtitle) => Column(
              children: [
                Center(
                  child: Container(
                    width: 86,
                    height: 86,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [_tgBlueLight, _tgBlue],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: _tgBlue.withOpacity(0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Transform.rotate(
                      angle: -0.42,
                      child: const Padding(
                        padding: EdgeInsets.only(right: 6, top: 2),
                        child: Icon(Icons.send_rounded,
                            size: 42, color: Colors.white),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, height: 1.5, color: muted),
                ),
              ],
            );

        Widget messageText() => Text(
              _message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: errColor, fontSize: 12),
            );

        Widget formPanel() => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [_tgBlueLight, _tgBlue],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _tgBlue.withOpacity(0.30),
                        blurRadius: 16,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                // ردیف کشور (بازکردن انتخاب‌گر کشور)
                InkWell(
                  onTap: _busy ? null : _pickCountry,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: line),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _countryName(),
                            style: TextStyle(fontSize: 16, color: Colors.white),
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down_rounded, color: Colors.white70),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                // پیش‌شماره (راست‌ترین خانه) + شماره ملی (راست‌چین)
                Row(
                  textDirection: TextDirection.rtl,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 84,
                      child: TextField(
                        controller: ccCtrl,
                        keyboardType: TextInputType.phone,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 17,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                        inputFormatters: [
                          LatinDigitsInputFormatter(),
                          LengthLimitingTextInputFormatter(4),
                        ],
                        decoration: underline(null).copyWith(
                          prefix: const Padding(
                            padding: EdgeInsets.only(left: 2),
                            child: Text('+',
                                style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white)),
                          ),
                          enabledBorder: const UnderlineInputBorder(
                              borderSide: BorderSide(color: Colors.white54)),
                          focusedBorder: const UnderlineInputBorder(
                              borderSide:
                                  BorderSide(color: Colors.white, width: 2)),
                          border: const UnderlineInputBorder(
                              borderSide: BorderSide(color: Colors.white54)),
                        ),
                        onChanged: (_) => _onInputChanged(),
                        onSubmitted: (_) => _start(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: ctrl,
                        keyboardType: TextInputType.phone,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontSize: 17,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                        inputFormatters: [
                          LatinDigitsInputFormatter(),
                          LengthLimitingTextInputFormatter(11),
                        ],
                        decoration: underline('912 345 6789').copyWith(
                          hintStyle: const TextStyle(
                              color: Colors.white70,
                              fontSize: 16,
                              letterSpacing: 1.2),
                          enabledBorder: const UnderlineInputBorder(
                              borderSide: BorderSide(color: Colors.white54)),
                          focusedBorder: const UnderlineInputBorder(
                              borderSide:
                                  BorderSide(color: Colors.white, width: 2)),
                          border: const UnderlineInputBorder(
                              borderSide: BorderSide(color: Colors.white54)),
                        ),
                        onChanged: (_) => _onInputChanged(),
                        onSubmitted: (_) => _start(),
                      ),
                    ),
                  ],
                ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                if (_message.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  messageText(),
                ],
                if (_notInTree) ...[
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.person_add_rounded),
                    label: Text(tr('ارتباط با مدیر برای ثبت شماره')),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _tgBlue,
                      side: const BorderSide(color: _tgBlue),
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _openAdminContact,
                  ),
                ],
                const SizedBox(height: 26),
                ElevatedButton(
                  style: nextBtnStyle,
                  onPressed: _busy ? null : _start,
                  child: _busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : Text(tr('بعدی')),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: _busy ? null : _qrLogin,
                  style: TextButton.styleFrom(foregroundColor: _tgBlue),
                  child: Text(tr('ورود با کد QR')),
                ),
              ],
            );

        Widget qrPanel() => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: line),
                    ),
                    child: _waitingToken.isEmpty
                        ? const SizedBox(
                            width: 220,
                            height: 220,
                            child: Center(
                              child: CircularProgressIndicator(
                                  color: _tgBlue),
                            ),
                          )
                        : QrImageView(
                            data: telegramBotStartUrl(_waitingToken),
                            version: QrVersions.auto,
                            size: 220,
                            backgroundColor: Colors.white,
                          ),
                  ),
                ),
                if (_message.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  messageText(),
                ],
                const SizedBox(height: 14),
                TextButton(
                  onPressed: _busy ? null : _cancelWaiting,
                  style: TextButton.styleFrom(foregroundColor: _tgBlue),
                  child: Text(tr('لغو')),
                ),
              ],
            );

        Widget waitingPanel() => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 30),
                const Center(
                  child: CircularProgressIndicator(color: _tgBlue),
                ),
                const SizedBox(height: 18),
                Text(
                  tr('در انتظار بازگشت از تلگرام…'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 14, fontWeight: FontWeight.bold, color: fg),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('پس از اشتراک شماره در ربات، به برنامه برگردید؛ ورودتان خودکار کامل می‌شود.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, height: 1.5, color: muted),
                ),
                if (_message.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  messageText(),
                ],
                const SizedBox(height: 22),
                ElevatedButton(
                  style: nextBtnStyle,
                  onPressed: _busy
                      ? null
                      : (kIsWeb ? _reopenBot : _openTelegramExternal),
                  child: Text(tr('باز کردن تلگرام')),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: _busy ? null : _cancelWaiting,
                  style: TextButton.styleFrom(foregroundColor: muted),
                  child: Text(tr('لغو')),
                ),
              ],
            );

        return Scaffold(
          backgroundColor: bg,
          appBar: AppBar(
            backgroundColor: bg,
            foregroundColor: fg,
            elevation: 0,
            scrolledUnderElevation: 0,
          ),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_waiting && !_showQr)
                        waitingPanel()
                      else ...[
                        header(
                          _showQr
                              ? tr('ورود با کد QR')
                              : tr('شماره تلفن شما'),
                          _showQr
                              ? tr('برای ورود، این کد را با تلگرام یک گوشی دیگر اسکن کنید.')
                              : tr('با ورود با تلگرام، شماره‌ی شما باید دقیقاً همان شماره‌ی ثبت‌شده در شجره‌نامه باشد.'),
                        ),
                        const SizedBox(height: 30),
                        if (_showQr) qrPanel() else formPanel(),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
