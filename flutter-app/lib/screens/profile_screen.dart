import 'package:flutter/material.dart';
import '../i18n.dart';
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
  String memberRelation = tr('فرزند');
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
                SnackBar(content: Text(tr('گزارش جدیدی برای ارسال نیست.'))));
      return;
    }
    final msg = ReportStore.buildMessage(
        me?.displayName ?? '', phoneCtrl.text.trim(), birth, pending);
    final ok = await sendToAdmin(trf('گزارش از {0}', [me?.displayName ?? '']), msg,
        uid: me?.id ?? '');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? tr('گزارش برای مدیر ارسال شد ✓')
            : tr('ارسال ممکن نشد — بعداً دوباره تلاش کنید.'))));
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
      if (f != null) relatives.add(MapEntry(tr('پدر'), f));
      if (m != null) relatives.add(MapEntry(tr('مادر'), m));
      if (p != null) relatives.add(MapEntry(tr('همسر'), p));
      for (final k in data.childrenIds(me!.id)) {
        final x = data.byId(k);
        if (x != null) relatives.add(MapEntry(tr('فرزند'), x));
      }
      for (final s in data.siblingsIds(me!.id)) {
        final x = data.byId(s);
        if (x != null) {
          relatives.add(MapEntry(x.gender == 'Female' ? tr('خواهر') : tr('برادر'), x));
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
        title:       Text(tr('تکمیل پروفایل و گزارش‌ها'))),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                        Text(tr('📱 اطلاعات من'),
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  if (inviterName.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.card_giftcard_rounded,
                            size: 16, color: Brand.coral),
                        const SizedBox(width: 6),
                        Text(trf('دعوت‌شده توسط: {0}', [inviterName]),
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
                              InputDecoration(labelText: tr('شماره‌ی تماس')),
                    onChanged: (v) => _saveField('phone_', v.trim()),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_month_rounded),
                          label: Text(birth.isEmpty
                              ? tr('تاریخ تولد (تقویم شمسی)')
                              : trf('تولد: {0}', [birth])),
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
                        Text(
                    tr('این اطلاعات در گزارش شما برای مدیر ارسال می‌شود و پس از تأیید در شجره ثبت می‌گردد.'),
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
                        Text(tr('👨‍👩‍👧 بررسی اعضای خانواده'),
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                        Text(tr('صحت اطلاعات هر نفر را بررسی کنید'),
                      style: TextStyle(fontSize: 11, color: Brand.textMuted)),
                  const SizedBox(height: 4),
                        Text(
                    tr('علامت‌ها: ✓ اطلاعات تأییدشده · ⚠ نیازمند بررسی یا تکمیل'),
                    style: TextStyle(fontSize: 10.5, color: Brand.textMuted),
                  ),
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
                            tooltip: tr('درست است'),
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                      content:
                                          Text(tr('تأیید شد ✓'))));
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.report_problem_rounded,
                                color: Brand.coral),
                            tooltip: tr('مشکل دارد'),
                            onPressed: () =>
                                _reportProblemDialog(e.value),
                          ),
                        ],
                      ),
                    ),
                  if (relatives.isEmpty)
                          Text(tr('عضوی ثبت نشده است'),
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
                        Text(tr('➕ گزارش عضو جدید'),
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                        Text(
                      tr('اگر عضوی از خانواده در شجره کم است، این‌جا گزارش دهید تا مدیر اضافه کند.'),
                      style: TextStyle(fontSize: 11, color: Brand.textMuted)),
                  const SizedBox(height: 10),
                  TextField(
                      controller: memberNameCtrl,
                      decoration:       InputDecoration(labelText: tr('نام عضو'))),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: memberRelation,
                    items:       [
                      DropdownMenuItem(value: tr('فرزند'), child: Text(tr('فرزند'))),
                      DropdownMenuItem(value: tr('برادر'), child: Text(tr('برادر'))),
                      DropdownMenuItem(value: tr('خواهر'), child: Text(tr('خواهر'))),
                      DropdownMenuItem(value: tr('همسر'), child: Text(tr('همسر'))),
                      DropdownMenuItem(value: tr('نوه'), child: Text(tr('نوه'))),
                      DropdownMenuItem(value: tr('سایر'), child: Text(tr('سایر'))),
                    ],
                    onChanged: (v) =>
                        setState(() => memberRelation = v ?? tr('سایر')),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                      controller: memberNoteCtrl,
                      decoration:       InputDecoration(
                          labelText: tr('توضیح (مثلاً فرزند من یا فرزند برادرم)'))),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label:       Text(tr('افزودن به گزارش‌ها')),
                    onPressed: () {
                      if (memberNameCtrl.text.trim().isEmpty) return;
                      _addReport(
                          'member',
                          '${memberNameCtrl.text.trim()} ($memberRelation)',
                          memberNoteCtrl.text.trim());
                      memberNameCtrl.clear();
                      memberNoteCtrl.clear();
                      ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
                          content: Text(tr('به گزارش‌ها اضافه شد ✓'))));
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
                  Text(trf('📤 گزارش‌های من ({0} مورد جدید)', [pendingCount]),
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
                          Text(tr('هنوز گزارشی ثبت نشده است'),
                        style: TextStyle(color: Brand.textMuted)),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Brand.coral),
                    icon: const Icon(Icons.send_rounded),
                    label:       Text(tr('ارسال گزارش به مدیر')),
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
                        Text(tr('💌 پیام‌های مدیر'),
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  FutureBuilder<List<AdminMessage>>(
                    future: fetchAdminMessages(),
                    builder: (ctx, snap) {
                      final replies = (snap.data ?? [])
                          .where((m) => isAdminReplyTitle(m.title))
                          .toList();
                      if (!snap.hasData) {
                        return       Text(tr('در حال دریافت…'),
                            style: TextStyle(
                                fontSize: 11, color: Brand.textMuted));
                      }
                      if (replies.isEmpty) {
                        return       Text(tr('پیامی از مدیر ندارید'),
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
        title: Text(trf('مشکل اطلاعات {0}', [person.displayName])),
        content: TextField(
          controller: noteCtrl,
          maxLines: 3,
          decoration:       InputDecoration(
              hintText: tr('مشکل را بنویسید… (مثلاً نام اشتباه است)')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child:       Text(tr('انصراف'))),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _addReport('problem', person.displayName, noteCtrl.text.trim());
              ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
                  content: Text(tr('مشکل ثبت شد و در گزارش به مدیر می‌رود ✓'))));
            },
            child:       Text(tr('ثبت در گزارش')),
          ),
        ],
      ),
    );
  }
}
