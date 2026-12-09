import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../invite_code.dart';
import '../report_store.dart';
import '../session.dart';
import '../theme.dart';
import 'admin_panel_screen.dart';
import 'identity_screen.dart';

class InviteGateScreen extends StatefulWidget {
  const InviteGateScreen({super.key});

  @override
  State<InviteGateScreen> createState() => _InviteGateScreenState();
}

class _InviteGateScreenState extends State<InviteGateScreen> {
  final ctrl = TextEditingController();
  bool busy = false;
  bool isAdminEntry = false;
  String message = '';

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = ctrl.text.trim();
    if (code.isEmpty) {
      setState(() => message = 'کد دعوت را وارد کنید.');
      return;
    }
    final norm = code.replaceAll('ي', 'ی').replaceAll('ك', 'ک');
    if (norm.contains('مدیر هستم') || norm.contains('مدیر')) {
      setState(() {
        busy = true;
        message = '';
      });
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminPanelScreen()),
      );
      if (mounted) {
        setState(() => busy = false);
      }
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    final parsed = await parseInviteCode(code);
    if (!mounted) return;
    if (parsed == null) {
      setState(() {
        busy = false;
        message = 'کد دعوت معتبر نیست. بررسی کنید یا کد جدید بگیرید.';
      });
      return;
    }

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

    if (!mounted) return;
    final notify = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('خوش آمدید! 🎉'),
        content: Text(
          creator != null
              ? 'شما از طرف «${creator.displayName}» دعوت شده‌اید.\n\nمی‌خواهید ورودتان به اطلاع مدیر برنامه برسد؟'
              : 'ورود شما تأیید شد.\n\nمی‌خواهید ورودتان به اطلاع مدیر برنامه برسد؟',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('بعداً')),
          ElevatedButton.icon(
            icon: const Icon(Icons.send_rounded),
            label: const Text('اطلاع به مدیر'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (notify == true) {
      final msg = ReportStore.buildMessage(
          target?.displayName ?? '', '', '', [
        ReportItem(
            type: 'register',
            subject: 'ثبت‌نام ${target?.displayName ?? ''}',
            note: 'از طرف ${creator?.displayName ?? 'مدیر'}',
            ts: ts),
      ]);
      await Share.share(msg);
    }
    if (!mounted) return;
    if (isAdminEntry) {
      final goAdmin = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => const AdminPanelScreen()),
      );
      if (goAdmin == null || !mounted) return;
    }
    Navigator.pop(context, true);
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
                    child: const Text('🌳', style: TextStyle(fontSize: 46)),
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
                              hintText: 'XXXXX-XXXXXX'),
                          onSubmitted: (_) => _submit(),
                        ),
                        const SizedBox(height: 6),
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
                              Navigator.pop(context, true);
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
                    onPressed: () {
                      Share.share(
                          'سلام، من نتوانستم وارد برنامه‌ی شجره‌نامه‌ی بگ‌زاده‌ها شوم.\nلطفاً راهنمایی یا کد دعوت جدید بفرستید.\nنام من: ');
                    },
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
