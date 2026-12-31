import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data.dart';
import '../i18n.dart';
import '../session.dart';
import '../sessions.dart';
import '../telegram_auth.dart';
import '../theme.dart';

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
  String _canonicalForAdmin = '';
  Timer? _donePoll;
  String _waitingToken = '';

  @override
  void initState() {
    super.initState();
    tgLoginScreenActive = true;
    final stream = telegramReturnStream();
    _linkSub = stream?.listen(_onLink, onError: (_) {});
  }

  @override
  void dispose() {
    tgLoginScreenActive = false;
    _donePoll?.cancel();
    _linkSub?.cancel();
    ccCtrl.dispose();
    ctrl.dispose();
    super.dispose();
  }

  Future<void> _onLink(Uri uri) async {
    if (_handling || !mounted) return;
    _handling = true;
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
    // تلگرام باید هرچه زودتر و نزدیک به لحظهٔ لمس کاربر باز شود (روی وب،
    // بلاک‌کنندهٔ پاپ‌آپ مرورگر به ژست کاربر نیاز دارد)؛ ذخیرهٔ نشست
    // در انتظار بلافاصله پس از آن انجام می‌شود.
    final launchFuture = launchUrl(
      Uri.parse(telegramBotStartUrl(token)),
      mode: LaunchMode.externalApplication,
    );
    await saveTgPending(token: token, phone: canonical);
    if (!mounted) return;
    setState(() => _waiting = true);
    _startDonePoll(token);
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
    await clearTgPending();
    if (!mounted) return;
    setState(() {
      _waiting = false;
      _message = '';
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
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('ورود با تلگرام')),
        backgroundColor: Brand.navy,
        foregroundColor: Colors.white,
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: Brand.gradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Brand.teal.withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.send_rounded,
                          size: 34,
                          color: Brand.teal,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      tr('با ورود با تلگرام، شماره‌ی شما باید دقیقاً همان شماره‌ی ثبت‌شده در شجره‌نامه باشد.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Brand.textMuted),
                    ),
                    const SizedBox(height: 16),
                    if (!_waiting) ...[
                      // پیش‌شماره (راست‌ترین خانه) + شماره ملی (راست‌چین).
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 96,
                            child: TextField(
                              controller: ccCtrl,
                              keyboardType: TextInputType.phone,
                              textDirection: TextDirection.ltr,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 17,
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.bold),
                              inputFormatters: [
                                LatinDigitsInputFormatter(),
                                LengthLimitingTextInputFormatter(4),
                              ],
                              decoration: InputDecoration(
                                labelText: tr('پیش‌شماره'),
                                prefixText: '+',
                                suffixIcon: IconButton(
                                  icon: const Icon(
                                      Icons.arrow_drop_down_rounded),
                                  tooltip: tr('انتخاب کشور'),
                                  onPressed: _pickCountry,
                                ),
                              ),
                              onChanged: (_) => _onInputChanged(),
                              onSubmitted: (_) => _start(),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: ctrl,
                              keyboardType: TextInputType.phone,
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(
                                  fontSize: 17,
                                  letterSpacing: 1.5,
                                  fontWeight: FontWeight.bold),
                              inputFormatters: [
                                LatinDigitsInputFormatter(),
                                LengthLimitingTextInputFormatter(11),
                              ],
                              decoration: InputDecoration(
                                labelText: tr('شماره موبایل'),
                                hintText: '912 345 6789',
                                hintStyle: TextStyle(
                                  color:
                                      Brand.textMuted.withOpacity(0.3),
                                  fontSize: 16,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              onChanged: (_) => _onInputChanged(),
                              onSubmitted: (_) => _start(),
                            ),
                          ),
                        ],
                      ),
                      if (_message.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          _message,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Brand.coral, fontSize: 12),
                        ),
                      ],
                      if (_notInTree) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.person_add_rounded),
                          label: Text(tr('ارتباط با مدیر برای ثبت شماره')),
                          onPressed: _openAdminContact,
                        ),
                      ],
                      const SizedBox(height: 16),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          textStyle: const TextStyle(
                              fontFamily: 'Vazirmatn',
                              fontSize: 14,
                              fontWeight: FontWeight.bold),
                        ),
                        onPressed: _busy ? null : _start,
                        child: _busy
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : Text(tr('تأیید')),
                      ),
                    ] else ...[
                      const Center(child: CircularProgressIndicator()),
                      const SizedBox(height: 14),
                      Text(
                        tr('در انتظار بازگشت از تلگرام…'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr('پس از اشتراک شماره در ربات، دکمهٔ «تأیید و ادامه» را بزنید تا به برنامه برگردید.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 12, color: Brand.textMuted),
                      ),
                      if (_message.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          _message,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Brand.coral, fontSize: 12),
                        ),
                      ],
                      const SizedBox(height: 16),
                      OutlinedButton(
                        onPressed: _busy ? null : _cancelWaiting,
                        child: Text(tr('لغو')),
                      ),
                      if (kIsWeb) ...[
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _busy ? null : _reopenBot,
                          child: Text(tr('تلگرام باز نشد؟ اینجا بزنید')),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
