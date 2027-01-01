import 'dart:async';
import '../i18n.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../privacy.dart';
import '../invite_code.dart';
import '../invite_code_attempt_lock.dart';
import '../notify_admin.dart';
import '../sessions.dart';
import '../report_store.dart';
import '../chat.dart';
import '../support_voice.dart';
import '../session.dart';
import '../telegram_auth.dart';
import '../theme.dart';
import 'telegram_login_screen.dart';
import 'admin_panel_screen.dart' deferred as admin_panel;
import 'identity_screen.dart' deferred as identity_screen;
import 'scan_screen.dart' deferred as scan_screen;

class InviteGateScreen extends StatefulWidget {
  final VoidCallback? onDone;
  const InviteGateScreen({super.key, this.onDone});

  @override
  State<InviteGateScreen> createState() => _InviteGateScreenState();
}

class _InviteGateScreenState extends State<InviteGateScreen> {
  final ctrl = TextEditingController();
  bool busy = false;
  String message = '';
  StreamSubscription<Uri>? _tgSub;
  bool _tgHandling = false;

  @override
  void initState() {
    super.initState();
    _initTelegramReturn();
  }

  @override
  void dispose() {
    _tgSub?.cancel();
    ctrl.dispose();
    super.dispose();
  }

  /// لینک بازگشتی ربات تلگرام: در وب پس از بارگذاری تازهٔ صفحه از روی URL،
  /// در نیتیو از جریان app_links (شروع سرد با getInitialLink هم پوشش داده می‌شود).
  Future<void> _initTelegramReturn() async {
    if (kIsWeb) {
      final uri = Uri.base;
      if (isTelegramReturnUri(uri) && mounted) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _handleTelegramUri(uri));
      }
      return;
    }
    _tgSub = telegramReturnStream()?.listen(_handleTelegramUri, onError: (_) {});
    try {
      final initial = await telegramInitialUri();
      if (initial != null && isTelegramReturnUri(initial) && mounted) {
        await _handleTelegramUri(initial);
      }
    } catch (_) {}
    unawaited(_resumeTelegramLink());
  }

  /// بازگشت خودکار به مبدأ: اگر کاربر بعد از اشتراک شماره در ربات، برنامه را
  /// از نو باز کند (پروسس قبلی کشته شده بود)، شمارهٔ ثبت‌شدهٔ روی سرور را
  /// پیدا می‌کنیم و ورود را همین‌جا کامل می‌کنیم.
  Future<void> _resumeTelegramLink() async {
    try {
      final pending = await loadTgPending();
      if (pending == null || _tgHandling || busy || !mounted) return;
      final phone = await fetchTelegramLinkedPhone(pending.token);
      if (phone == null || _tgHandling || !mounted) return;
      _tgHandling = true;
      final outcome = await verifyTelegramPhoneOnServer(phone);
      if (outcome.type == TgLoginOutcomeType.success) {
        await establishTelegramSession(outcome.personId, outcome.token,
            deviceCredential: outcome.deviceCredential, phoneIntl: phone);
        await clearTgPending();
        tgSignalLoginDone(pending.token);
      }
      _tgHandling = false;
      if (!mounted) return;
      if (outcome.type == TgLoginOutcomeType.success) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('خوش آمدید! ورود با موفقیت انجام شد ✓'))));
        await Future.delayed(const Duration(milliseconds: 900));
        if (mounted) _finish();
        return;
      }
      setState(() => message = tgOutcomeMessage(outcome));
    } catch (_) {
      _tgHandling = false;
    }
  }

  Future<void> _handleTelegramUri(Uri uri) async {
    if (_tgHandling || busy || tgLoginScreenActive || !mounted) return;
    _tgHandling = true;
    final ctx = context;
    showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 16),
            Expanded(child: Text(tr('در حال بررسی ورود با تلگرام…'))),
          ],
        ),
      ),
    );
    TgLoginOutcome outcome;
    try {
      outcome = await handleTelegramReturnUri(uri) ??
          const TgLoginOutcome(TgLoginOutcomeType.expired);
    } catch (_) {
      outcome = const TgLoginOutcome(TgLoginOutcomeType.offline);
    }
    if (mounted) Navigator.of(ctx).pop();
    _tgHandling = false;
    if (!mounted) return;
    if (outcome.type == TgLoginOutcomeType.success) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('خوش آمدید! ورود با موفقیت انجام شد ✓'))));
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) _finish();
      return;
    }
    setState(() => message = tgOutcomeMessage(outcome));
  }

  Future<void> _openTelegramLogin() async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const TelegramLoginScreen()),
    );
    if (ok == true && mounted && Session.myId.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('خوش آمدید! ورود با موفقیت انجام شد ✓'))));
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) _finish();
    }
  }

  void _finish() {
    widget.onDone?.call();
    if (widget.onDone == null && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  String _inviteLockMessage(Duration remaining) {
    final minutes = (remaining.inSeconds + 59) ~/ 60;
    return tr('به‌دلیل چند تلاش ناموفق، ورود با کد دعوت موقتاً قفل شده است. ') +
        trf('{0} دقیقهٔ دیگر دوباره تلاش کنید.', [minutes]);
  }

  Future<void> _rejectInvite(String reason) async {
    final status = await InviteCodeAttemptLock.recordFailure();
    if (!mounted) return;
    setState(() {
      busy = false;
      message = status.lockRemaining != null
          ? _inviteLockMessage(status.lockRemaining!)
          : trf('{0}\nتلاش باقی‌مانده: {1}', [reason, status.attemptsRemaining]);
    });
  }

  Future<void> _submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });

    if (await Sessions.deviceBlocked()) {
      if (!mounted) return;
      setState(() {
        busy = false;
        message = tr('این دستگاه توسط مدیر مسدود شده است و امکان ورود ندارد.');
      });
      return;
    }
    if (!mounted) return;

    final code = ctrl.text.trim();
    if (code.isEmpty) {
      setState(() {
        busy = false;
        message = tr('کد دعوت را وارد کنید.');
      });
      return;
    }
    final norm = code.replaceAll('ي', 'ی').replaceAll('ك', 'ک');
    if (norm.contains('مدیر')) {
      try {
        await admin_panel.loadLibrary();
      } catch (_) {
        if (mounted) {
          setState(() {
            busy = false;
            message = tr('بارگذاری پنل مدیریت انجام نشد. اتصال اینترنت را بررسی کنید.');
          });
        }
        return;
      }
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => admin_panel.AdminPanelScreen(asRoute: true)),
      );
      if (mounted) setState(() => busy = false);
      return;
    }

    final lockRemaining = await InviteCodeAttemptLock.remainingLock();
    if (!mounted) return;
    if (lockRemaining != null) {
      setState(() {
        busy = false;
        message = _inviteLockMessage(lockRemaining);
      });
      return;
    }

    final parsed = await parseInviteCode(code);
    if (!mounted) return;
    if (parsed == null) {
      await _rejectInvite(tr('کد دعوت معتبر نیست. بررسی کنید یا کد جدید بگیرید.'));
      return;
    }
    if (parsed.expired) {
      await _rejectInvite(
          tr('مهلت این کد دعوت تمام شده است. برای کد جدید با شخص دعوت‌کننده یا مدیر تماس بگیرید.'));
      return;
    }

    var checkTarget = AppData.instance.byId(parsed.targetId);
    if (!isLineageMember(checkTarget)) {
      // به‌روزرسانی پس‌زمینه ممکن است همین حالا داده را جایگزین کرده باشد؛
      // پس از آرام‌شدن، یک‌بار دیگر از روی دادهٔ تازه بررسی کن.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (!mounted) return;
      checkTarget = AppData.instance.byId(parsed.targetId);
      if (!isLineageMember(checkTarget)) {
        await _rejectInvite(
            tr('ورود فقط از خط پدری مجاز است: پدر شما باید از طایفهٔ میر محمد خان باشد. این کد پذیرفته نشد.'));
        return;
      }
    }

    final deceasedTarget = AppData.instance.byId(parsed.targetId);
    if (deceasedTarget != null && deceasedTarget.deceased) {
      await _rejectInvite(
          tr('برای افراد فوت‌شده کد دعوت صادر نمی‌شود و ورود به پروفایل ایشان ممکن نیست. این کد پذیرفته نشد.'));
      return;
    }

    final devId = await Sessions.deviceId();
    final devLbl = Sessions.deviceLabel();
    final redeem = await redeemInviteOnServer(code, deviceId: devId, deviceLabel: devLbl);
    if (!mounted) return;
    if (!redeem.ok) {
      if (redeem.error == 'already_used') {
        await _rejectInvite(tr('این کد دعوت قبلاً استفاده شده است. برای ورود مجدد، کد جدید دریافت کنید.'));
        return;
      }
      if (redeem.error == 'revoked') {
        await _rejectInvite(tr('این کد دعوت توسط مدیر ابطال شده است.'));
        return;
      }
      if (redeem.error == 'expired') {
        await _rejectInvite(tr('مهلت این کد دعوت تمام شده است.'));
        return;
      }
      if (redeem.error == 'person_deceased' ||
          redeem.error == 'person_not_found') {
        await _rejectInvite(
            tr('ورود به پروفایل این شخص ممکن نیست (فوت‌شده یا ناموجود در شجره). این کد پذیرفته نشد.'));
        return;
      }
      if (redeem.error == 'rate_limited') {
        await _rejectInvite(tr('تعداد تلاش‌ها بیش از حد مجاز است. چند دقیقهٔ دیگر تلاش کنید.'));
        return;
      }
      // اگر کد قدیمیِ قبل از نسخه سرورمحور بود یا اتصال موقتاً قطع بود،
      // نشست تازه از سرور درخواست می‌شود تا در حالت گذار کاربران قفل نشوند.
      await issueServerSession(
        parsed.targetId,
        entryMethod: 'invite_code_legacy',
        deviceId: devId,
        deviceLabel: devLbl,
      );
    } else if (redeem.token.isNotEmpty) {
      await Session.setAuthToken(redeem.token);
    }

    await InviteCodeAttemptLock.reset();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('unlocked', true);
    await prefs.setString('my_id', parsed.targetId);
    if (parsed.creatorId.isNotEmpty) {
      await prefs.setString('inviter', parsed.creatorId);
    }
    await prefs.setString('entry_method', tr('کد دعوت'));
    await Session.load();

    final data = AppData.instance;
    final target = data.byId(parsed.targetId);
    final creator = parsed.creatorId.isNotEmpty
        ? data.byId(parsed.creatorId)
        : null;
    final ts =
        DateTime.now().toString().substring(0, 16).replaceAll('T', ' ');
    await ReportStore.add(
      parsed.targetId,
      ReportItem(
        type: 'register',
        subject: trf('ثبت‌نام {0}', [target?.displayName ?? parsed.targetId]),
        note: trf('از طرف {0}', [creator?.displayName ?? tr('مدیر')]),
        ts: ts,
      ),
    );
    // Registration notifications are best-effort; network latency must not
    // keep a successfully authenticated person at the invite gate.
    unawaited(sendToAdmin(
      trf('ثبت‌نام جدید: {0}', [target?.displayName ?? parsed.targetId]),
      trf('از طرف: {0}\nزمان: {1}', [creator?.displayName ?? tr('مدیر'), ts]),
    ));

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
        content: Text(tr('خوش آمدید! ورود با موفقیت انجام شد ✓'))));
    await Future.delayed(const Duration(milliseconds: 900));
    _finish();
  }

  Future<void> _contactAdmin() async {
    final ctrl = TextEditingController();
    final vr = VoiceRecorder();
    VoiceClip? clip;
    var sec = 0;
    Timer? timer;
    if (!mounted) return;
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setD) {
          return AlertDialog(
            title:       Row(
              children: [
                Icon(Icons.support_agent_rounded, size: 20),
                SizedBox(width: 8),
                Text(tr('ارتباط با مدیر'), style: TextStyle(fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                        Text(
                    tr('اگر نتوانستید وارد شوید، پیام متنی یا صوتی بگذارید؛ مدیر پیگیری می‌کند.'),
                    style: TextStyle(
                        fontSize: 12.5, color: Brand.textMuted, height: 1.6),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ctrl,
                    maxLines: 4,
                    decoration:       InputDecoration(hintText: tr('متن پیام…')),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor:
                              vr.recording ? Brand.coral : Brand.navy,
                          side: BorderSide(
                              color: vr.recording ? Brand.coral : Brand.teal),
                          textStyle: const TextStyle(
                              fontFamily: 'Vazirmatn', fontSize: 12),
                        ),
                        icon: Icon(
                          vr.recording ? Icons.stop_rounded : Icons.mic_rounded,
                          size: 17,
                        ),
                        label: Text(vr.recording
                            ? trf('{0} ثانیه — توقف', [faDigits(sec)])
                            : tr('پیام صوتی')),
                        onPressed: () async {
                          if (!vr.recording) {
                            final ok = await vr.start();
                            if (!ok) {
                              setD(() {});
                              return;
                            }
                            sec = 0;
                            timer?.cancel();
                            timer = Timer.periodic(
                                const Duration(seconds: 1), (_) {
                              sec++;
                              if (ctx.mounted) {
                                setD(() {});
                              } else {
                                timer?.cancel();
                              }
                            });
                            setD(() {});
                          } else {
                            timer?.cancel();
                            final c = await vr.stop();
                            setD(() => clip = c);
                          }
                        },
                      ),
                      if (clip != null) ...[
                        const SizedBox(width: 8),
                        const Icon(Icons.check_circle_rounded,
                            color: Colors.green, size: 17),
                        const SizedBox(width: 4),
                              Text(tr('صوتی ضبط شد'),
                            style:
                                TextStyle(fontSize: 11.5, color: Brand.teal)),
                        IconButton(
                          tooltip: tr('حذف صوت'),
                          icon: const Icon(Icons.delete_outline, size: 17),
                          onPressed: () => setD(() => clip = null),
                        ),
                      ],
                    ],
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
                onPressed: () {
                  final hasText = ctrl.text.trim().isNotEmpty;
                  if (!hasText && clip == null) return;
                  Navigator.pop(ctx, true);
                },
                child:       Text(tr('ارسال')),
              ),
            ],
          );
        });
      },
    );
    timer?.cancel();
    if (vr.recording) await vr.cancel();
    if (sent != true || !mounted) return;
    final text = ctrl.text.trim();
    var ok = false;
    if (clip != null) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final key = 'adm_${now}_${text.hashCode}';
      ok = await ChatService.postWithFile('adminbox', {
        'ty': 'msg',
        'k': key,
        'id': key,
        'n': tr('درخواست کمک برای ورود'),
        'x': text.isEmpty ? tr('پیام صوتی') : text,
        'i': 'adm',
        't': now,
      }, clip!.bytes, 'sup_$now.${clip!.ext}');
    } else {
      ok = await sendToAdmin(tr('درخواست کمک برای ورود'), text);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? tr('پیام شما برای مدیر ارسال شد ✓ به‌زودی با شما تماس می‌گیرد.')
            : tr('ارسال ممکن نشد — اینترنت را بررسی و دوباره تلاش کنید.'))));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: Brand.gradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Image.asset('assets/icon.png', width: 66, height: 66),
                  ),
                  const SizedBox(height: 14),
                        Text(
                    tr('بگ‌زاده‌های بانه'),
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                        Text(
                    tr('شبکه‌ی خصوصی طایفه‌ی میر محمد خان'),
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 26),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      children: [
                              Text(tr('کد دعوت خود را وارد کنید'),
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15)),
                        const SizedBox(height: 6),
                              Text(
                          tr('با کد دعوت، مستقیم وارد پروفایل خود می‌شوید.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 11, color: Brand.textMuted),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: ctrl,
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                              fontSize: 17,
                              letterSpacing: 1.5,
                              fontWeight: FontWeight.bold),
                          decoration: InputDecoration(
                              hintText: 'XXXX-XXXX',
                              hintStyle: TextStyle(
                                color: Colors.black26,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 2,
                              )),
                          onSubmitted: (_) => _submit(),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Brand.navy,
                              side: const BorderSide(color: Brand.teal),
                              minimumSize: const Size.fromHeight(40),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              textStyle: const TextStyle(
                                  fontFamily: 'Vazirmatn',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600),
                            ),
                            icon: const Icon(Icons.qr_code_scanner_rounded),
                            label:       Text(tr('اسکن بارکد / QR')),
                            onPressed: busy
                                ? null
                                : () async {
                                    try {
                                      await scan_screen.loadLibrary();
                                    } catch (_) {
                                      return;
                                    }
                                    if (!mounted) return;
                                    final code = await Navigator.push<String>(
                                      context,
                                      MaterialPageRoute(
                                          builder: (_) => scan_screen.ScanScreen()),
                                    );
                                    if (code != null && code.isNotEmpty && mounted) {
                                      ctrl.text = code;
                                      _submit();
                                    }
                                  },
                          ),
                        ),
                        if (message.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(message,
                              style: const TextStyle(
                                  color: Brand.coral, fontSize: 12)),
                        ],
                        const SizedBox(height: 14),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size.fromHeight(42),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            textStyle: const TextStyle(
                                fontFamily: 'Vazirmatn',
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold),
                          ),
                          onPressed: busy ? null : _submit,
                          child: busy
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2))
                              :       Text(tr('ورود با کد دعوت')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                        Text(tr('— یا —'),
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Brand.navy,
                      minimumSize: const Size(260, 52),
                    ),
                    icon: const Icon(Icons.badge_rounded),
                    label:       Text(tr('احراز هویت پله‌به‌پله (بدون کد)')),
                    onPressed: busy
                        ? null
                        : () async {
                            try {
                              await identity_screen.loadLibrary();
                            } catch (_) {
                              return;
                            }
                            if (!mounted) return;
                            final ok = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => identity_screen.IdentityScreen()),
                            );
                            if (ok == true && mounted) {
                              _finish();
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Brand.navy,
                      minimumSize: const Size(260, 52),
                    ),
                    icon: const Icon(Icons.send_rounded),
                    label: Text(tr('ورود با تلگرام')),
                    onPressed: busy ? null : _openTelegramLogin,
                  ),
                  const SizedBox(height: 16),
                        Text(
                    tr('اگر کد دعوت ندارید، با احراز هویت پله‌به‌پله وارد شوید:\nنام، فامیلی، نام پدر و پدربزرگ — سپس چند سؤال از اقوام'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                  const SizedBox(height: 14),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF14213D),
                        backgroundColor: const Color(0xFFF2B138),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10)),
                    icon: const Icon(Icons.support_agent_rounded, size: 18),
                    label:       Text(tr('نتوانستم وارد شوم — ارتباط با مدیر')),
                    onPressed: busy ? null : _contactAdmin,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
