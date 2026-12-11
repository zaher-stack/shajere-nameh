import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../chat.dart';
import '../data.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';

/// بازبینی و تأیید اطلاعات خانوادگی هنگام اولین ورود
/// گزارش‌ها با کلید خانواده یکتا می‌شوند تا اعضای یک خانواده تکراری گزارش ندهند
class FamilyReviewScreen extends StatefulWidget {
  const FamilyReviewScreen({super.key});

  /// آیا این خانواده قبلاً توسط یکی از اعضا بازبینی شده؟
  static Future<bool> familyAlreadyDone(String familyKey) async {
    try {
      final list = await ChatService.syncLatest(
          'family_reports', 'famrep_cache', 'id');
      for (final m in list) {
        if ('${m['ty']}' == 'famrep' &&
            '${m['fk']}' == familyKey &&
            '${m['uid']}' != Session.myId) {
          return true;
        }
      }
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('fam_done_$familyKey') ?? false;
  }

  static String familyKeyOf(Person p) {
    return p.fatherId.isNotEmpty ? p.fatherId : p.id;
  }

  @override
  State<FamilyReviewScreen> createState() => _FamilyReviewScreenState();
}

class _ReviewItem {
  final String pid;
  final String role;
  String status = 'ok'; // ok | fix
  final TextEditingController fix = TextEditingController();
  _ReviewItem(this.pid, this.role);
}

class _FamilyReviewScreenState extends State<FamilyReviewScreen> {
  final data = AppData.instance;
  late Person me;
  final items = <_ReviewItem>[];
  final additions = <Map<String, String>>[];
  bool sent = false;

  final nameCtrl = TextEditingController();
  String addRole = 'فرزند';
  final spouseNameCtrl = TextEditingController();
  bool spouseBagzadeh = false;
  final spouseFatherCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    me = data.byId(Session.myId) ?? Person(
        id: Session.myId,
        name: '',
        given: '',
        surnameNow: '',
        surnameAtBirth: '',
        nickname: '',
        gender: '',
        deceased: false,
        fatherId: '',
        motherId: '',
        partnerId: '',
        partnerName: '',
        birthYear: '',
        birthPlace: '',
        bio: '',
        mobile: '',
        address: '',
        profession: '');
    _build();
  }

  void _build() {
    items.clear();
    final f = me.fatherId.isNotEmpty ? data.byId(me.fatherId) : null;
    final m = me.motherId.isNotEmpty ? data.byId(me.motherId) : null;
    if (f != null) items.add(_ReviewItem(f.id, 'پدر'));
    if (m != null) items.add(_ReviewItem(m.id, 'مادر'));
    final sp = me.partnerId.isNotEmpty ? data.byId(me.partnerId) : null;
    if (sp != null) items.add(_ReviewItem(sp.id, 'همسر'));
    for (final k in data.childrenIds(me.id)) {
      final p = data.byId(k);
      if (p != null) {
        items.add(_ReviewItem(
            k, p.gender == 'Female' ? 'فرزند (دختر)' : 'فرزند (پسر)'));
      }
    }
    for (final s in data.siblingsIds(me.id)) {
      final p = data.byId(s);
      if (p != null) {
        items.add(_ReviewItem(
            s, p.gender == 'Female' ? 'خواهر' : 'برادر'));
      }
    }
  }

  Future<void> _submit() async {
    final reportItems = <Map<String, dynamic>>[];
    for (final it in items) {
      reportItems.add({
        'pid': it.pid,
        'role': it.role,
        'st': it.status,
        'fix': it.fix.text.trim(),
      });
    }
    for (final a in additions) {
      reportItems.add({'role': a['role'], 'name': a['name'], 'st': 'add'});
    }
    if (spouseNameCtrl.text.trim().isNotEmpty || spouseBagzadeh) {
      reportItems.add({
        'role': 'همسر/مادر — اطلاعات تکمیلی',
        'name': spouseNameCtrl.text.trim(),
        'bagzadeh': spouseBagzadeh,
        'father': spouseFatherCtrl.text.trim(),
        'st': 'spouseinfo',
      });
    }
    final fk = FamilyReviewScreen.familyKeyOf(me);
    final now = DateTime.now().millisecondsSinceEpoch;
    await ChatService.post('family_reports', {
      'ty': 'famrep',
      'id': 'fr_${Session.myId}_$now',
      'uid': Session.myId,
      'fk': fk,
      'name': me.displayName,
      'items': reportItems,
      't': now,
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('fam_done_$fk', true);
    await prefs.setBool('fam_review_done', true);
    try {
      await ChatService.post('famnotify', {
        'ty': 'fn',
        'id': 'fn_$now',
        'x': 'گزارش شجره‌نامه از ${me.displayName}',
        't': now,
      });
    } catch (_) {}
    setState(() => sent = true);
  }

  @override
  Widget build(BuildContext context) {
    if (sent) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('✅', style: TextStyle(fontSize: 54)),
                const SizedBox(height: 12),
                const Text('گزارش شما برای مدیر ارسال شد',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text(
                    'از شما سپاسگزاریم. اطلاعات تأیید/اصلاح‌شده توسط مدیر در شجره‌نامه اعمال می‌شود.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Brand.textMuted, height: 1.8)),
                const SizedBox(height: 20),
                ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('ورود به برنامه')),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('📋 تأیید اطلاعات خانوادگی'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: const Color(0xFFEAF4F2),
                borderRadius: BorderRadius.circular(12)),
            child: const Text(
                'لطفاً اطلاعات خانواده‌ی خود را بررسی کنید: اگر درست است «تأیید»، اگر اشکالی دارد «مغایرت» را بزنید و مورد درست را بنویسید. اگر عضوی از خانواده کم است، «افزودن عضو» را بزنید.',
                style: TextStyle(fontSize: 11.5, height: 1.8)),
          ),
          const SizedBox(height: 12),
          for (final it in items) _itemCard(it),
          const SizedBox(height: 8),
          _addBox(),
          const SizedBox(height: 12),
          _spouseBox(),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                backgroundColor: Brand.navy,
                padding: const EdgeInsets.symmetric(vertical: 14)),
            icon: const Icon(Icons.send_rounded),
            label: const Text('ثبت و ارسال گزارش برای مدیر',
                style: TextStyle(fontSize: 13)),
            onPressed: _submit,
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _itemCard(_ReviewItem it) {
    final p = data.byId(it.pid);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: it.status == 'ok'
                  ? const Color(0xFFE0DAD2)
                  : const Color(0xFFFFC9C0))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                    '${displayNameFor(p ?? me, myId: Session.myId, isAdmin: Session.isAdmin)}  —  ${it.role}',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.check_circle_rounded,
                    size: 22,
                    color: it.status == 'ok'
                        ? const Color(0xFF2E9E5B)
                        : Colors.grey.shade300),
                onPressed: () => setState(() => it.status = 'ok'),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.cancel_rounded,
                    size: 22,
                    color: it.status == 'fix'
                        ? Brand.coral
                        : Colors.grey.shade300),
                onPressed: () => setState(() => it.status = 'fix'),
              ),
            ],
          ),
          if (it.status == 'fix')
            TextField(
              controller: it.fix,
              decoration: const InputDecoration(
                  hintText: 'مورد درست را بنویسید…',
                  isDense: true,
                  border: OutlineInputBorder()),
            ),
        ],
      ),
    );
  }

  Widget _addBox() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE0DAD2))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('➕ افزودن عضو جدید خانواده',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          for (final a in additions)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• ${a['name']} — ${a['role']}',
                  style: const TextStyle(fontSize: 11)),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      hintText: 'نام کامل', isDense: true, border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: addRole,
                isDense: true,
                items: const [
                  DropdownMenuItem(value: 'پدر', child: Text('پدر')),
                  DropdownMenuItem(value: 'مادر', child: Text('مادر')),
                  DropdownMenuItem(value: 'همسر', child: Text('همسر')),
                  DropdownMenuItem(value: 'فرزند', child: Text('فرزند')),
                  DropdownMenuItem(value: 'برادر', child: Text('برادر')),
                  DropdownMenuItem(value: 'خواهر', child: Text('خواهر')),
                ],
                onChanged: (v) => setState(() => addRole = v ?? 'فرزند'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.person_add_rounded, size: 18),
            label: const Text('افزودن به فهرست گزارش'),
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              setState(() {
                additions.add({'name': nameCtrl.text.trim(), 'role': addRole});
                nameCtrl.clear();
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _spouseBox() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: const Color(0xFFFFF6EC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFFE0BD))),
      child: Material(
        color: Colors.transparent,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('🌹 اطلاعات مادر یا همسر',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(
            controller: spouseNameCtrl,
            decoration: const InputDecoration(
                labelText: 'نام کامل مادر یا همسر',
                isDense: true,
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            value: spouseBagzadeh,
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('آیا از طایفه‌ی بگ‌زاده‌هاست؟',
                style: TextStyle(fontSize: 11.5)),
            onChanged: (v) => setState(() => spouseBagzadeh = v ?? false),
          ),
          if (spouseBagzadeh)
            TextField(
              controller: spouseFatherCtrl,
              decoration: const InputDecoration(
                  hintText: 'نام کامل پدرش — مثلاً: فرج بگ احمدی دارینه',
                  isDense: true,
                  border: OutlineInputBorder()),
            ),
        ],
      ),
      ),
    );
  }
}
