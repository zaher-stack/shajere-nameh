import 'package:flutter/material.dart';
import '../notif.dart';
import '../privacy.dart';
import '../session.dart';
import '../sessions.dart';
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
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: children),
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await Session.load();
    final l = await Sessions.of(Session.myId);
    if (!mounted) return;
    setState(() {
      mine = l;
      loading = false;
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
                  for (final s in mine)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(
                            s.id == Sessions.currentId
                                ? Icons.phone_android_rounded
                                : Icons.devices_other_rounded,
                            color: s.id == Sessions.currentId
                                ? Brand.teal
                                : Brand.textMuted),
                        title: Text(s.device,
                            style: const TextStyle(fontSize: 12)),
                        subtitle: Text(
                            '${s.city.isEmpty ? s.ip : '${s.city} (${s.ip})'}\n${_fmt(s.t)}',
                            style: const TextStyle(fontSize: 10.5)),
                        isThreeLine: true,
                        trailing: s.id == Sessions.currentId
                            ? const Text('دستگاه فعلی',
                                style:
                                    TextStyle(fontSize: 10, color: Brand.teal))
                            : null,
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
