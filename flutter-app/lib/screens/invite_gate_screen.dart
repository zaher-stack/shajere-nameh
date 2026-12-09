import 'package:flutter/material.dart';
import '../invite_code.dart';
import '../theme.dart';
import 'identity_screen.dart';
import 'wizard_screen.dart';

class InviteGateScreen extends StatefulWidget {
  const InviteGateScreen({super.key});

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

  Future<void> _submit() async {
    final code = ctrl.text.trim();
    if (code.isEmpty) {
      setState(() => message = 'کد دعوت را وارد کنید.');
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    final pid = await personIdFromCode(code);
    if (!mounted) return;
    if (pid == null) {
      setState(() {
        busy = false;
        message = 'کد دعوت معتبر نیست. بررسی کنید یا کد جدید بگیرید.';
      });
      return;
    }
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => WizardScreen(personId: pid)),
    );
    if (ok == true && mounted) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        busy = false;
      });
    }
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
                          'این کد را از مدیر خانواده یا یکی از بستگان درجه‌ی یک دریافت کرده‌اید.',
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
                              fontSize: 18,
                              letterSpacing: 2,
                              fontWeight: FontWeight.bold),
                          decoration: const InputDecoration(
                              hintText: 'XXXXX-XXXXXX'),
                          onSubmitted: (_) => _submit(),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
