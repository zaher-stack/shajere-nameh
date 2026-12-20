import 'package:flutter/material.dart';
import '../notif.dart';
import '../privacy.dart';
import '../session.dart';
import '../sessions.dart';
import '../notify_admin.dart';
import '../theme.dart';
import '../view_scope.dart';

/// تنظیمات صدا و نوتیفیکیشن
class NotifSettingsScreen extends StatefulWidget {
  const NotifSettingsScreen({super.key});

  @override
  State<NotifSettingsScreen> createState() => _NotifSettingsScreenState();
}

class _NotifSettingsScreenState extends State<NotifSettingsScreen> {
  @override
  void initState() {
    super.initState();
    // مقدار واقعی ذخیره‌شده را تازه بخوان تا وضعیت قبلی کاربر نمایش داده شود
    NotifService.loadSettings().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: const Text('🔔 صدا و نوتیفیکیشن'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _box([
            SwitchListTile(
              value: NotifService.enabled,
              title: const Text('دریافت نوتیفیکیشن',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              subtitle: const Text(
                  'اعلان پیام‌های جدید روی گوشی نمایش داده شود',
                  style: TextStyle(fontSize: 11)),
              onChanged: (v) async {
                setState(() => NotifService.enabled = v);
                await NotifService.saveSettings();
              },
            ),
            const Divider(),
            SwitchListTile(
              value: NotifService.sound,
              title: const Text('صدای اعلان',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              subtitle: const Text('زنگ هشدار هنگام دریافت پیام',
                  style: TextStyle(fontSize: 11)),
              onChanged: NotifService.enabled
                  ? (v) async {
                      setState(() => NotifService.sound = v);
                      await NotifService.saveSettings();
                    }
                  : null,
            ),
          ]),
          const SizedBox(height: 12),
          _box([
            const Text('گفتگوهای بی‌صدا',
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: Brand.navy)),
            const SizedBox(height: 8),
            if (MuteStore.ids.isEmpty)
              const Text('فعلاً هیچ گفتگویی سکوت نشده است.',
                  style: TextStyle(fontSize: 11, color: Brand.textMuted))
            else
              for (final id in MuteStore.ids)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.notifications_off_rounded,
                      size: 17, color: Brand.textMuted),
                  title: Text(_label(id),
                      style: const TextStyle(fontSize: 11.5)),
                  trailing: TextButton(
                    child: const Text('فعال‌کردن اعلان',
                        style: TextStyle(fontSize: 10.5)),
                    onPressed: () async {
                      await MuteStore.toggle(id);
                      setState(() {});
                    },
                  ),
                ),
          ]),
        ],
      ),
    );
  }

  String _label(String id) {
    if (id == 'public') return 'عمومی طایفه';
    if (id.startsWith('dm_')) return 'چت شخصی';
    return 'کانال/گروه $id';
  }

  Widget _box(List<Widget> children) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE8E2D8))),
        child: Material(
          color: Colors.transparent,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ),
      );
}

/// نشست‌های فعال (امنیت حساب)
class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<UserSession> mine = [];
  bool loading = true;
  String myDu = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await Session.load();
      if (Session.sessionId.isNotEmpty) Sessions.currentId = Session.sessionId;
      myDu = await Sessions.deviceId();
      // رمزگشایی پیام‌های ریموت (PBKDF2 per-message) می‌تواند طولانی شود؛
      // اسپینر نباید برای همیشه بماند — بعد از ۳۰ ثانیه حالت خالی نمایش داده می‌شود.
      final l = await Sessions.of(Session.myId)
          .timeout(const Duration(seconds: 30));
      if (!mounted) return;
      setState(() {
        mine = l;
        loading = false;
      });
    } catch (_) {
      // خطا در دریافت ریموت نباید اسپینر را برای همیشه نگه دارد
      if (!mounted) return;
      setState(() => loading = false);
    }
  }

  /// هر دستگاه = یک ردیف (رکوردهای هم‌شناسه گروه می‌شوند)
  List<List<UserSession>> _groups() {
    final map = <String, List<UserSession>>{};
    for (final s in mine) {
      // یک ردیف برای هر اسم دستگاه (نسخه‌های قدیمی du خالی/متفاوت دارند؛
      // یک گوشی نباید دو ردیف شود — درخواست کاربر: اسم‌های مشابه یکی شوند)
      final key = s.device;
      map.putIfAbsent(key, () => []).add(s);
    }
    final groups = map.values.toList();
    for (final g in groups) {
      g.sort((a, b) => b.t.compareTo(a.t));
    }
    groups.sort((a, b) => a.first.t.compareTo(b.first.t));
    return groups;
  }

  bool _isCurrent(List<UserSession> g) {
    if (g.any((s) => s.id == Sessions.currentId)) return true;
    final du = g.first.du;
    return du.isNotEmpty && du == myDu;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: const Text('🔐 نشست‌های فعال'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: const Color(0xFFEAF4F2),
                        borderRadius: BorderRadius.circular(12)),
                    child: const Text(
                        'هر ورود به برنامه در این‌جا ثبت می‌شود: چه دستگاهی، در چه زمان و مکانی. اگر ورود ناشناسی دیدید، فوراً به مدیر اطلاع دهید.',
                        style: TextStyle(fontSize: 11, height: 1.8)),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Brand.navy,
                        padding: const EdgeInsets.symmetric(vertical: 12)),
                    icon: const Icon(Icons.campaign_rounded, size: 18),
                    label: const Text('اطلاع به مدیر درباره‌ی نشست‌های من',
                        style: TextStyle(fontSize: 12)),
                    onPressed: () async {
                      final det = mine
                          .take(5)
                          .map((s) =>
                              '• ${s.device} — ${s.city.isEmpty ? s.ip : s.city} (${_fmt(s.t)})')
                          .join('\n');
                      final ok = await sendToAdmin(
                          'گزارش نشست‌های ${mine.isNotEmpty ? mine.first.name : Session.myId}',
                          'کاربر درخواست بررسی نشست‌هایش را دارد:\n$det',
                          uid: Session.myId);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(ok
                              ? 'گزارش برای مدیر ارسال شد ✓'
                              : 'ارسال ممکن نشد')));
                    },
                  ),
                  const SizedBox(height: 12),
                  for (final g in _groups())
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(
                            _isCurrent(g)
                                ? Icons.phone_android_rounded
                                : Icons.devices_other_rounded,
                            color: _isCurrent(g)
                                ? Brand.teal
                                : Brand.textMuted),
                        title: Text(g.first.device,
                            style: const TextStyle(fontSize: 12)),
                        subtitle: Text(
                            'آخرین ورود: ${_fmt(g.first.t)}'
                            '${g.length > 1 ? '  ·  ${g.length} ورود ثبت‌شده' : ''}',
                            style: const TextStyle(fontSize: 10.5)),
                        trailing: _isCurrent(g)
                            ? const Text('دستگاه فعلی شما',
                                style:
                                    TextStyle(fontSize: 10, color: Brand.teal))
                            : const Icon(Icons.chevron_left_rounded,
                                color: Brand.textMuted),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => DeviceLoginsScreen(
                                    records: g,
                                    isCurrent: _isCurrent(g),
                                    du: g.first.du)),
                          );
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                  if (mine.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('هنوز نشستی ثبت نشده است.',
                          style: TextStyle(color: Brand.textMuted)),
                    ),
                ],
              ),
      ),
    );
  }

  String _fmt(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')} — ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}

/// جزئیات یک دستگاه: همهٔ زمان‌های ورود + غیرفعال‌سازی (به‌جز دستگاه فعلی)
class DeviceLoginsScreen extends StatelessWidget {
  final List<UserSession> records;
  final bool isCurrent;
  final String du;
  const DeviceLoginsScreen(
      {super.key,
      required this.records,
      required this.isCurrent,
      this.du = ''});

  String _fmt(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')} — ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final device = records.isNotEmpty ? records.first.device : 'دستگاه';
    final who = records.isNotEmpty && records.first.name.isNotEmpty
        ? records.first.name
        : Session.myId;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: const Text('📱 جزئیات دستگاه'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: const Color(0xFFEAF4F2),
                borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(device,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Brand.navy)),
                const SizedBox(height: 4),
                Text(
                    '${records.length} ورود ثبت شده — آخرین ورود: ${_fmt(records.first.t)}',
                    style:
                        const TextStyle(fontSize: 11, color: Brand.textMuted)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text('زمان‌های ورود:',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: Brand.navy)),
          const SizedBox(height: 6),
          for (final s in records)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading:
                    const Icon(Icons.login_rounded, size: 16, color: Brand.teal),
                title: Text(_fmt(s.t),
                    style: const TextStyle(fontSize: 11.5)),
                subtitle: Text(s.city.isEmpty ? s.ip : '${s.city} (${s.ip})',
                    style: const TextStyle(fontSize: 10)),
              ),
            ),
          const SizedBox(height: 16),
          if (isCurrent)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: const Color(0xFFFFF6EC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Brand.coral.withOpacity(0.4))),
              child: const Text(
                  'این گوشیِ خود شماست؛ گزینهٔ غیرفعال‌سازی برای دستگاه فعلی در دسترس نیست.',
                  style: TextStyle(
                      fontSize: 11.5, height: 1.8, color: Brand.navy)),
            )
          else
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    padding: const EdgeInsets.symmetric(vertical: 12)),
                icon: const Icon(Icons.block_rounded, size: 18),
                label: const Text('غیرفعال کردن این گوشی',
                    style: TextStyle(fontSize: 12)),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('غیرفعال کردن دستگاه'),
                      content: Text(
                          'گوشی «$device» از این پس امکان ورود نخواهد داشت. مطمئنید؟'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('انصراف')),
                        ElevatedButton(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.red),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('غیرفعال شود')),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await Blocklist.block(device, Session.myId,
                      du: du.isNotEmpty ? du : device);
                  await sendToAdmin('غیرفعال‌سازی دستگاه توسط کاربر',
                      'کاربر «$who» دستگاه «$device» را غیرفعال کرد.',
                      uid: Session.myId);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('دستگاه غیرفعال شد ✓')));
                    Navigator.pop(context);
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}
