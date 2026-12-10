import 'package:flutter/material.dart';
import '../view_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../jalali.dart';
import '../jalali_picker.dart';
import '../notify_admin.dart';
import '../report_store.dart';
import '../theme.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final phoneCtrl = TextEditingController();
  String birth = '';
  Person? me;
  List<ReportItem> reports = [];
  final memberNameCtrl = TextEditingController();
  final memberNoteCtrl = TextEditingController();
  String memberRelation = 'فرزند';
  String inviterName = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    phoneCtrl.dispose();
    memberNameCtrl.dispose();
    memberNoteCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('my_id') ?? '';
    final p = id.isNotEmpty ? AppData.instance.byId(id) : null;
    final inviterId = prefs.getString('inviter') ?? '';
    setState(() {
      me = p;
      phoneCtrl.text = prefs.getString('profile_phone_$id') ?? (p?.mobile ?? '');
      birth = prefs.getString('profile_birth_$id') ?? '';
      inviterName = inviterId.isNotEmpty
          ? (AppData.instance.byId(inviterId)?.displayName ?? inviterId)
          : '';
    });
    reports = await ReportStore.load(id);
    setState(() {});
  }

  Future<void> _saveField(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('my_id') ?? '';
    await prefs.setString('profile_$key$id', value);
  }

  Future<void> _addReport(String type, String subject, String note) async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('my_id') ?? '';
    await ReportStore.add(
      id,
      ReportItem(
        type: type,
        subject: subject,
        note: note,
        ts: DateTime.now().toString().substring(0, 16).replaceAll('T', ' '),
      ),
    );
    reports = await ReportStore.load(id);
    setState(() {});
  }

  Future<void> _sendReport() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('my_id') ?? '';
    final pending = reports.where((e) => !e.sent).toList();
    if (pending.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('گزارش جدیدی برای ارسال نیست.')));
      return;
    }
    final msg = ReportStore.buildMessage(
        me?.displayName ?? '', phoneCtrl.text.trim(), birth, pending);
    final ok = await sendToAdmin('گزارش از ${me?.displayName ?? ''}', msg);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? 'گزارش برای مدیر ارسال شد ✓'
            : 'ارسال ممکن نشد — بعداً دوباره تلاش کنید.')));
    if (ok) {
      await ReportStore.markAllSent(id);
      reports = await ReportStore.load(id);
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final relatives = <MapEntry<String, Person>>[];
    if (me != null) {
      final f = me!.fatherId.isNotEmpty ? data.byId(me!.fatherId) : null;
      final m = me!.motherId.isNotEmpty ? data.byId(me!.motherId) : null;
      final p = me!.partnerId.isNotEmpty ? data.byId(me!.partnerId) : null;
      if (f != null) relatives.add(MapEntry('پدر', f));
      if (m != null) relatives.add(MapEntry('مادر', m));
      if (p != null) relatives.add(MapEntry('همسر', p));
      for (final k in data.childrenIds(me!.id)) {
        final x = data.byId(k);
        if (x != null) relatives.add(MapEntry('فرزند', x));
      }
      for (final s in data.siblingsIds(me!.id)) {
        final x = data.byId(s);
        if (x != null) {
          relatives.add(MapEntry(x.gender == 'Female' ? 'خواهر' : 'برادر', x));
        }
      }
    }
    final pendingCount = reports.where((e) => !e.sent).length;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: const Text('تکمیل پروفایل و گزارش‌ها')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('📱 اطلاعات من',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  if (inviterName.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.card_giftcard_rounded,
                            size: 16, color: Brand.coral),
                        const SizedBox(width: 6),
                        Text('دعوت‌شده توسط: $inviterName',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration:
                        const InputDecoration(labelText: 'شماره‌ی تماس'),
                    onChanged: (v) => _saveField('phone_', v.trim()),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_month_rounded),
                          label: Text(birth.isEmpty
                              ? 'تاریخ تولد (تقویم شمسی)'
                              : 'تولد: $birth'),
                          onPressed: () async {
                            final picked = await showJalaliDatePicker(context);
                            if (picked != null) {
                              setState(() => birth = picked.format());
                              _saveField('birth_', birth);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'این اطلاعات در گزارش شما برای مدیر ارسال می‌شود و پس از تأیید در شجره ثبت می‌گردد.',
                    style: TextStyle(fontSize: 10.5, color: Brand.textMuted),
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('👨‍👩‍👧 بررسی اعضای خانواده',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text('صحت اطلاعات هر نفر را بررسی کنید',
                  const SizedBox(height: 4),
                  const Text(
                    'علامت‌ها: ✓ اطلاعات تأییدشده · ⚠ نیازمند بررسی یا تکمیل',
                    style: TextStyle(fontSize: 10.5, color: Brand.textMuted),
                  ),
                      style: TextStyle(fontSize: 11, color: Brand.textMuted)),
                  for (final e in relatives)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.person_outline_rounded),
                      title: Text(e.value.displayName,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold)),
                      subtitle: Text(e.key,
                          style: const TextStyle(fontSize: 10.5)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.check_circle_rounded,
                                color: Brand.teal),
                            tooltip: 'درست است',
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content:
                                          Text('تأیید شد ✓')));
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.report_problem_rounded,
                                color: Brand.coral),
                            tooltip: 'مشکل دارد',
                            onPressed: () =>
                                _reportProblemDialog(e.value),
                          ),
                        ],
                      ),
                    ),
                  if (relatives.isEmpty)
                    const Text('عضوی ثبت نشده است',
                        style: TextStyle(color: Brand.textMuted)),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('➕ گزارش عضو جدید',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text(
                      'اگر عضوی از خانواده در شجره کم است، این‌جا گزارش دهید تا مدیر اضافه کند.',
                      style: TextStyle(fontSize: 11, color: Brand.textMuted)),
                  const SizedBox(height: 10),
                  TextField(
                      controller: memberNameCtrl,
                      decoration: const InputDecoration(labelText: 'نام عضو')),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: memberRelation,
                    items: const [
                      DropdownMenuItem(value: 'فرزند', child: Text('فرزند')),
                      DropdownMenuItem(value: 'برادر', child: Text('برادر')),
                      DropdownMenuItem(value: 'خواهر', child: Text('خواهر')),
                      DropdownMenuItem(value: 'همسر', child: Text('همسر')),
                      DropdownMenuItem(value: 'نوه', child: Text('نوه')),
                      DropdownMenuItem(value: 'سایر', child: Text('سایر')),
                    ],
                    onChanged: (v) =>
                        setState(() => memberRelation = v ?? 'سایر'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                      controller: memberNoteCtrl,
                      decoration: const InputDecoration(
                          labelText: 'توضیح (مثلاً فرزند من یا فرزند برادرم)')),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('افزودن به گزارش‌ها'),
                    onPressed: () {
                      if (memberNameCtrl.text.trim().isEmpty) return;
                      _addReport(
                          'member',
                          '${memberNameCtrl.text.trim()} ($memberRelation)',
                          memberNoteCtrl.text.trim());
                      memberNameCtrl.clear();
                      memberNoteCtrl.clear();
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('به گزارش‌ها اضافه شد ✓')));
                    },
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('📤 گزارش‌های من ($pendingCount مورد جدید)',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  for (var i = 0; i < reports.length; i++)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        reports[i].type == 'member'
                            ? Icons.person_add_rounded
                            : Icons.report_rounded,
                        color: reports[i].sent ? Brand.textMuted : Brand.coral,
                      ),
                      title: Text(reports[i].subject,
                          style: const TextStyle(fontSize: 12.5)),
                      subtitle: Text(
                          '${reports[i].note} ${reports[i].sent ? '· ارسال‌شده' : ''}',
                          style: const TextStyle(fontSize: 10.5)),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline_rounded,
                            size: 18),
                        onPressed: () async {
                          final prefs = await SharedPreferences.getInstance();
                          final id = prefs.getString('my_id') ?? '';
                          await ReportStore.remove(id, i);
                          reports = await ReportStore.load(id);
                          setState(() {});
                        },
                      ),
                    ),
                  if (reports.isEmpty)
                    const Text('هنوز گزارشی ثبت نشده است',
                        style: TextStyle(color: Brand.textMuted)),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Brand.coral),
                    icon: const Icon(Icons.send_rounded),
                    label: const Text('ارسال گزارش به مدیر'),
                    onPressed: _sendReport,
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('💌 پیام‌های مدیر',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  FutureBuilder<List<AdminMessage>>(
                    future: fetchAdminMessages(),
                    builder: (ctx, snap) {
                      final replies = (snap.data ?? [])
                          .where((m) => m.title.startsWith('پاسخ مدیر'))
                          .toList();
                      if (!snap.hasData) {
                        return const Text('در حال دریافت…',
                            style: TextStyle(
                                fontSize: 11, color: Brand.textMuted));
                      }
                      if (replies.isEmpty) {
                        return const Text('پیامی از مدیر ندارید',
                            style: TextStyle(
                                fontSize: 11, color: Brand.textMuted));
                      }
                      return Column(
                        children: [
                          for (final m in replies.take(10))
                            Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEAF4F2),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(m.title,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12)),
                                  Text(m.body,
                                      style: const TextStyle(fontSize: 11)),
                                  Text(m.time,
                                      style: const TextStyle(
                                          fontSize: 9.5,
                                          color: Brand.textMuted)),
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  void _reportProblemDialog(Person person) {
    final noteCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('مشکل اطلاعات ${person.displayName}'),
        content: TextField(
          controller: noteCtrl,
          maxLines: 3,
          decoration: const InputDecoration(
              hintText: 'مشکل را بنویسید… (مثلاً نام اشتباه است)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _addReport('problem', person.displayName, noteCtrl.text.trim());
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('مشکل ثبت شد و در گزارش به مدیر می‌رود ✓')));
            },
            child: const Text('ثبت در گزارش'),
          ),
        ],
      ),
    );
  }
}
                  
                  ),
