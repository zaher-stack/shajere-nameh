import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../privacy.dart';
import '../invite_code.dart';
import '../invite_code_attempt_lock.dart';
import '../notify_admin.dart';
import '../sessions.dart';
import '../report_store.dart';
import '../session.dart';
import '../theme.dart';
import 'admin_panel_screen.dart';
import 'identity_screen.dart';
import 'scan_screen.dart';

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

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  void _finish() {
    widget.onDone?.call();
    if (widget.onDone == null && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  String _inviteLockMessage(Duration remaining) {
    final minutes = (remaining.inSeconds + 59) ~/ 60;
    return 'به‌دلیل چند تلاش ناموفق، ورود با کد دعوت موقتاً قفل شده است. '
        '$minutes دقیقهٔ دیگر دوباره تلاش کنید.';
  }

  Future<void> _rejectInvite(String reason) async {
    final status = await InviteCodeAttemptLock.recordFailure();
    if (!mounted) return;
    setState(() {
      busy = false;
      message = status.lockRemaining != null
          ? _inviteLockMessage(status.lockRemaining!)
          : '$reason\nتلاش باقی‌مانده: ${status.attemptsRemaining}';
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
        message = 'این دستگاه توسط مدیر مسدود شده است و امکان ورود ندارد.';
      });
      return;
    }
    if (!mounted) return;

    final code = ctrl.text.trim();
    if (code.isEmpty) {
      setState(() {
        busy = false;
        message = 'کد دعوت را وارد کنید.';
      });
      return;
    }
    final norm = code.replaceAll('ي', 'ی').replaceAll('ك', 'ک');
    if (norm.contains('مدیر')) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminPanelScreen()),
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
      await _rejectInvite('کد دعوت معتبر نیست. بررسی کنید یا کد جدید بگیرید.');
      return;
    }
    if (parsed.expired) {
      await _rejectInvite(
          'مهلت این کد دعوت تمام شده است. برای کد جدید با شخص دعوت‌کننده یا مدیر تماس بگیرید.');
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
            'ورود فقط از خط پدری مجاز است: پدر شما باید از طایفهٔ میر محمد خان باشد. این کد پذیرفته نشد.');
        return;
      }
    }

    await InviteCodeAttemptLock.reset();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('unlocked', true);
    await prefs.setString('my_id', parsed.targetId);
    if (parsed.creatorId.isNotEmpty) {
      await prefs.setString('inviter', parsed.creatorId);
    }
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
        subject: 'ثبت‌نام ${target?.displayName ?? parsed.targetId}',
        note: 'از طرف ${creator?.displayName ?? 'مدیر'}',
        ts: ts,
      ),
    );
    // Registration notifications are best-effort; network latency must not
    // keep a successfully authenticated person at the invite gate.
    unawaited(sendToAdmin(
      'ثبت‌نام جدید: ${target?.displayName ?? parsed.targetId}',
      'از طرف: ${creator?.displayName ?? 'مدیر'}\nزمان: $ts',
    ));

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('خوش آمدید! ورود با موفقیت انجام شد ✓')));
    await Future.delayed(const Duration(milliseconds: 900));
    _finish();
  }

  Future<void> _contactAdmin() async {
    final ok = await sendToAdmin(
      'درخواست کمک برای ورود',
      'کاربری نتوانسته وارد برنامه شود و درخواست راهنمایی/کد دعوت دارد.',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? 'پیام شما برای مدیر ارسال شد ✓ به‌زودی با شما تماس می‌گیرد.'
            : 'ارسال ممکن نشد — بعداً دوباره تلاش کنید.')));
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
                    child: Image.asset('assets/icon.png', width: 48, height: 48),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'بگ‌زاده‌های بانه',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'شبکه‌ی خصوصی طایفه‌ی میر محمد خان',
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
                        const Text('کد دعوت خود را وارد کنید',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15)),
                        const SizedBox(height: 6),
                        const Text(
                          'با کد دعوت، مستقیم وارد پروفایل خود می‌شوید.',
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
                          decoration: const InputDecoration(
                              hintText: 'XXXXX-XXXXX-XXX-XXXXXX'),
                          onSubmitted: (_) => _submit(),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Brand.navy,
                              side: const BorderSide(color: Brand.teal),
                            ),
                            icon: const Icon(Icons.qr_code_scanner_rounded),
                            label: const Text('اسکن بارکد / QR'),
                            onPressed: busy
                                ? null
                                : () async {
                                    final code = await Navigator.push<String>(
                                      context,
                                      MaterialPageRoute(
                                          builder: (_) => const ScanScreen()),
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
                          onPressed: busy ? null : _submit,
                          child: busy
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2))
                              : const Text('ورود با کد دعوت'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('— یا —',
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Brand.navy,
                      minimumSize: const Size(260, 52),
                    ),
                    icon: const Icon(Icons.badge_rounded),
                    label: const Text('احراز هویت پله‌به‌پله (بدون کد)'),
                    onPressed: busy
                        ? null
                        : () async {
                            final ok = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const IdentityScreen()),
                            );
                            if (ok == true && mounted) {
                              _finish();
                            }
                          },
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'اگر کد دعوت ندارید، با احراز هویت پله‌به‌پله وارد شوید:\nنام، فامیلی، نام پدر و پدربزرگ — سپس چند سؤال از اقوام',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                  const SizedBox(height: 14),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withOpacity(0.12)),
                    icon: const Icon(Icons.support_agent_rounded, size: 18),
                    label: const Text('نتوانستم وارد شوم — ارتباط با مدیر'),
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
