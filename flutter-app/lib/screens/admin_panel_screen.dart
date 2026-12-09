import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../crypto.dart';
import '../data.dart';
import '../family_echo.dart';
import '../notify_admin.dart';
import '../theme.dart';
import '../updater.dart';

const String kDefaultAdminPass = '@Razaraza7070';

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  bool gateOpen = false;
  final gateCtrl = TextEditingController();
  String message = '';

  final adminOldCtrl = TextEditingController();
  final adminNewCtrl = TextEditingController();
  final adminNew2Ctrl = TextEditingController();
  List<AdminMessage> adminMsgs = [];
  bool adminMsgsLoaded = false;

  @override
  void dispose() {
    gateCtrl.dispose();
    adminOldCtrl.dispose();
    adminNewCtrl.dispose();
    adminNew2Ctrl.dispose();
    super.dispose();
  }

  Future<void> _openGate() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('admin_pass_hash') ?? '';
    final inputHash = await sha256Hex(gateCtrl.text.trim());
    final defaultHash = await sha256Hex(kDefaultAdminPass);
    final ok = stored.isNotEmpty
        ? inputHash == stored
        : inputHash == defaultHash;
    if (ok) {
      setState(() {
        gateOpen = true;
        message = '';
      });
    } else {
      setState(() => message = 'رمز پنل اشتباه است.');
    }
  }

  Future<void> _changeAdminPass() async {
    final oldHash = await sha256Hex(adminOldCtrl.text.trim());
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('admin_pass_hash') ??
        await sha256Hex(kDefaultAdminPass);
    if (oldHash != stored) {
      setState(() => message = 'رمز فعلی پنل اشتباه است.');
      return;
    }
    if (adminNewCtrl.text.trim().length < 4) {
      setState(() => message = 'رمز جدید باید حداقل ۴ کاراکتر باشد.');
      return;
    }
    if (adminNewCtrl.text.trim() != adminNew2Ctrl.text.trim()) {
      setState(() => message = 'تکرار رمز جدید یکسان نیست.');
      return;
    }
    await prefs.setString('admin_pass_hash', await sha256Hex(adminNewCtrl.text.trim()));
    adminOldCtrl.clear();
    adminNewCtrl.clear();
    adminNew2Ctrl.clear();
    setState(() => message = 'رمز پنل مدیریت تغییر کرد ✓');
  }

  Future<void> _changeFamilyPass() async {}

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('پنل مدیریت')),
      body: !gateOpen ? _buildGate() : _buildPanel(),
    );
  }

  Widget _buildGate() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Brand.navy.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.admin_panel_settings_rounded,
                  size: 46, color: Brand.navy),
            ),
            const SizedBox(height: 16),
            const Text('ورود مدیر',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text('رمز اختصاصی مدیر را وارد کنید',
                style: TextStyle(color: Brand.textMuted, fontSize: 12)),
            const SizedBox(height: 20),
            TextField(
              controller: gateCtrl,
              obscureText: true,
              textAlign: TextAlign.center,
              decoration: const InputDecoration(hintText: 'رمز پنل مدیریت'),
              onSubmitted: (_) => _openGate(),
            ),
            if (message.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(message,
                  style: const TextStyle(color: Brand.coral, fontSize: 12)),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _openGate,
              child: const Text('ورود به پنل'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPanel() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (message.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF4F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(message,
                style: const TextStyle(fontSize: 12.5, height: 1.8)),
          ),
        _section(
          Icons.lock_rounded,
          'تغییر رمز پنل مدیریت',
          'این رمز فقط برای ورود شما به پنل است.',
          [
            TextField(
                controller: adminOldCtrl,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'رمز فعلی پنل')),
            const SizedBox(height: 8),
            TextField(
                controller: adminNewCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'رمز جدید')),
            const SizedBox(height: 8),
            TextField(
                controller: adminNew2Ctrl,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'تکرار رمز جدید')),
            const SizedBox(height: 10),
            ElevatedButton(
                onPressed: _changeAdminPass,
                child: const Text('ذخیره‌ی رمز پنل')),
          ],
        ),
        _section(
          Icons.mark_unread_chat_alt_rounded,
          'پیام‌های اعضا',
          'پیام‌های ثبت‌نام، گزارش‌ها و درخواست‌های کمک — مستقیم از داخل برنامه.',
          [
            Text(
              !adminMsgsLoaded
                  ? 'برای دریافت پیام‌ها، دکمه‌ی زیر را بزنید.'
                  : adminMsgs.isEmpty
                      ? 'پیامی موجود نیست.'
                      : '${adminMsgs.length} پیام دریافت شد.',
              style: const TextStyle(fontSize: 11.5, color: Brand.textMuted),
            ),
            const SizedBox(height: 8),
            for (final m in adminMsgs.take(20))
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F9FC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.title,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12)),
                    Text(m.body, style: const TextStyle(fontSize: 11)),
                    Text(m.time,
                        style: const TextStyle(
                            fontSize: 9.5, color: Brand.textMuted)),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('دریافت پیام‌های جدید'),
              onPressed: () async {
                final msgs = await fetchAdminMessages();
                setState(() {
                  adminMsgs = msgs;
                  adminMsgsLoaded = true;
                });
              },
            ),
          ],
        ),
        _section(
          Icons.sync_rounded,
          'همگام‌سازی با Family Echo',
          'برنامه به‌صورت خودکار تغییرات شجره را از Family Echo دریافت می‌کند. '
              'با این دکمه می‌توانید همین حالا بررسی کنید.',
          [
            ValueListenableBuilder<String>(
              valueListenable: FamilyEchoSync.status,
              builder: (ctx, s, _) => Text(
                s.isEmpty ? 'آخرین وضعیت: —' : s,
                style: const TextStyle(fontSize: 11.5, color: Brand.textMuted),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.cloud_sync_rounded),
              label: const Text('همگام‌سازی الان'),
              onPressed: () async {
                FamilyEchoSync.status.value = 'در حال بررسی…';
                await Updater.syncFamilyEchoNow();
                await Updater.checkAll();
              },
            ),
          ],
        ),
        _section(
          Icons.system_update_rounded,
          'به‌روزرسانی‌ها',
          'برنامه به‌صورت خودکار داده‌ها را به‌روز نگه می‌دارد.',
          [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('بررسی به‌روزرسانی'),
                    onPressed: () async {
                      await Updater.checkAll();
                      if (!context.mounted) return;
                      final has = Updater.updateDownloadUrl.value != null;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(has
                              ? 'نسخه‌ی جدید برنامه موجود است.'
                              : 'همه‌چیز به‌روز است ✓')));
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'نسخه‌ی فعلی برنامه: $kAppVersion',
              style: const TextStyle(fontSize: 11, color: Brand.textMuted),
            ),
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _section(IconData icon, String title, String desc, List<Widget> kids) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 19, color: Brand.navy),
                const SizedBox(width: 8),
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14.5)),
              ],
            ),
            const SizedBox(height: 6),
            Text(desc,
                style: const TextStyle(
                    fontSize: 11.5, color: Brand.textMuted, height: 1.7)),
            const SizedBox(height: 12),
            ...kids,
          ],
        ),
      ),
    );
  }
}
