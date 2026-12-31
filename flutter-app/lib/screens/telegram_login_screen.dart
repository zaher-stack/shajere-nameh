import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../session.dart';
import '../sessions.dart';
import '../telegram_auth.dart';
import '../theme.dart';

/// صفحهٔ ورود با تلگرام: شماره وارد می‌شود، کاربر به ربات هدایت می‌شود و
/// پس از اشتراک شماره از طریق لینک بازگشتی (ربات) مقایسه و ورود انجام می‌شود.
class TelegramLoginScreen extends StatefulWidget {
  const TelegramLoginScreen({super.key});

  @override
  State<TelegramLoginScreen> createState() => _TelegramLoginScreenState();
}

class _TelegramLoginScreenState extends State<TelegramLoginScreen> {
  final ctrl = TextEditingController();
  StreamSubscription<Uri>? _linkSub;
  bool _busy = false;
  bool _waiting = false;
  bool _handling = false;
  String _message = '';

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
    _linkSub?.cancel();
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

  Future<void> _start() async {
    if (_busy || _waiting) return;
    setState(() {
      _busy = true;
      _message = '';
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
    final phone = normalizePhoneNational(ctrl.text);
    if (!isValidPhoneNational(phone)) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = tr(
            'شماره موبایل معتبر نیست. شماره را با پیش‌شماره‌ی ایران وارد کنید.');
      });
      return;
    }
    final token = newTelegramToken();
    await saveTgPending(token: token, phoneNational: phone);
    if (!mounted) return;
    setState(() => _waiting = true);
    bool launched = false;
    try {
      launched = await launchUrl(
        Uri.parse(telegramBotStartUrl(token)),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      launched = false;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!launched) {
      await clearTgPending();
      if (!mounted) return;
      setState(() {
        _waiting = false;
        _message = tr('باز کردن تلگرام ممکن نشد. دوباره تلاش کنید.');
      });
    }
  }

  Future<void> _cancelWaiting() async {
    await clearTgPending();
    if (!mounted) return;
    setState(() {
      _waiting = false;
      _message = '';
    });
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
                      TextField(
                        controller: ctrl,
                        keyboardType: TextInputType.phone,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: const TextStyle(
                            fontSize: 17,
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.bold),
                        decoration: InputDecoration(
                          labelText: tr('شماره موبایل'),
                          prefixText: '+98 ',
                          hintText: tr('مثال: 09123456789'),
                        ),
                        onSubmitted: (_) => _start(),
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
