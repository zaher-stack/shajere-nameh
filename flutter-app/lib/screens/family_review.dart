import 'package:flutter/material.dart';
import '../i18n.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../chat.dart';
import '../data.dart';
import '../privacy.dart';
import '../funds.dart';
import '../session.dart';
import '../theme.dart';

/// ویزارد پله‌ای تأیید اطلاعات خانوادگی — «اولین ورود هر شخص به پروفایلش».
///
/// هر مرحله یک نسبت را می‌پرسد (ترتیب سفارش کاربر):
/// پدر ← پدربزرگ ← فرزندان ← برادران ← خواهران ← مادر ← همسر ← مادربزرگ پدری
///
/// برای نسبت‌هایی که با ازدواج وارد شده‌اند (مادر، همسر، مادربزرگ‌ها) علاوه بر
/// نام خودشان، نام پدر و مادرشان هم پرسیده می‌شود و اگر از طایفه میرمحمدخان
/// باشند علامت می‌خورد تا مدیر آن‌ها را در شجره‌نامه وارد کند.
///
/// گزارش پس از ثبت برای مدیر می‌رود؛ با تأیید مدیر، کاربر اطلاع «اطلاعات شما
/// آپدیت شد» می‌گیرد و در بخش «اطلاعات خانوار» می‌تواند دوباره گزارش دهد.
class FamilyReviewScreen extends StatefulWidget {
  const FamilyReviewScreen({super.key});

  /// آیا این شخص قبلاً گزارش داده؟ (به‌ازای هر شخص، نه هر ورود)
  static Future<bool> personAlreadyDone() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('fam_review_done') == true) return true;
      final me = Session.myId;
      if (me.isEmpty) return false;
      return prefs.getBool('fam_done_$me') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// آیا این خانواده قبلاً توسط یکی از اعضا بازبینی شده؟ (سازگاری قدیمی)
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

/// یک نسبت داخل یک مرحله
class _Rel {
  final String role;
  final String pid; // '' یعنی در شجره‌نامه ثبت نشده
  final String curName;
  String status; // ok | fix | missing
  final fix = TextEditingController();
  final fatherCtrl = TextEditingController();
  final motherCtrl = TextEditingController();
  bool tribe = false;

  _Rel({
    required this.role,
    required this.pid,
    required this.curName,
    this.status = 'ok',
  }) {
    if (pid.isEmpty) status = 'missing';
  }
}

/// یک مرحله از ویزارد
class _Step {
  final String title;
  final String hint;
  final String addRole;
  final bool marriedIn; // پرسش نام پدر/مادر + پرچم طایفه
  final List<_Rel> rels;
  final List<Map<String, String>> additions = [];
  final addCtrl = TextEditingController();

  _Step({
    required this.title,
    required this.hint,
    required this.rels,
    required this.addRole,
    this.marriedIn = false,
  });
}

class _FamilyReviewScreenState extends State<FamilyReviewScreen> {
  final data = AppData.instance;
  late Person me;
  final steps = <_Step>[];
  int cur = 0;
  bool sent = false;
  bool approved = false;
  String approvedAt = '';

  @override
  void initState() {
    super.initState();
    me = data.byId(Session.myId) ??
        Person(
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
    _checkApproved();
  }

  @override
  void dispose() {
    for (final s in steps) {
      s.addCtrl.dispose();
      for (final r in s.rels) {
        r.fix.dispose();
        r.fatherCtrl.dispose();
        r.motherCtrl.dispose();
      }
    }
    super.dispose();
  }

  Person? _byId(String id) => id.isEmpty ? null : data.byId(id);

  String _nameOf(Person? p) => p == null
      ? ''
      : displayNameFor(p, myId: Session.myId, isAdmin: Session.isAdmin);

  void _addStep(String title, String hint, List<Person?> people,
      {required String addRole, bool marriedIn = false, String Function(Person?)? roleOf}) {
    final rels = <_Rel>[];
    for (final p in people) {
      rels.add(_Rel(
        role: roleOf != null
            ? roleOf(p)
            : addRole,
        pid: p?.id ?? '',
        curName: _nameOf(p),
      ));
    }
    // نبودِ هیچ‌عضوی → یک ردیف «ثبت‌نشده» برای نوشتن نام
    if (rels.isEmpty) {
      rels.add(_Rel(role: addRole, pid: '', curName: ''));
    }
    steps.add(_Step(
        title: title, hint: hint, rels: rels, addRole: addRole, marriedIn: marriedIn));
  }

  void _build() {
    steps.clear();
    final father = _byId(me.fatherId);
    final mother = _byId(me.motherId);
    final spouse = _byId(me.partnerId);
    final grandfather = father == null ? null : _byId(father.fatherId);
    final paternalGM = father == null ? null : _byId(father.motherId);

    final bloodHint =
        tr('اگر نام درست است «تأیید»، اگر اشتباه است «مغایرت» بزنید و نام درست را بنویسید. اگر عضوی ثبت نشده، نامش را در فرم افزودن بنویسید.');
    final marriageHint =
        tr('این نسبت با ازدواج وارد خانواده شده است؛ لطفاً نام خودش، نام پدر و نام مادرش را هم بنویسید. اگر از طایفه میرمحمدخان است علامت بزنید تا در شجره‌نامه ثبت شود.');

    _addStep(tr('پدر'), bloodHint, [father],
        addRole: tr('پدر'),
        roleOf: (_) => tr('پدر'));
    _addStep(tr('پدربزرگ (پدرِ پدر)'), bloodHint, [grandfather],
        addRole: tr('پدربزرگ'), roleOf: (_) => tr('پدربزرگ'));
    _addStep(tr('فرزندان'), bloodHint, [
      for (final k in data.childrenIds(me.id)) _byId(k)
    ], addRole: tr('فرزند'), roleOf: (p) {
      if (p == null) return tr('فرزند');
      return p.gender == 'Female' ? tr('فرزند (دختر)') : tr('فرزند (پسر)');
    });
    _addStep(tr('برادران'), bloodHint, [
      for (final s in data.siblingsIds(me.id))
        if (_byId(s)?.gender != 'Female') _byId(s)
    ], addRole: tr('برادر'), roleOf: (_) => tr('برادر'));
    _addStep(tr('خواهران'), bloodHint, [
      for (final s in data.siblingsIds(me.id))
        if (_byId(s)?.gender == 'Female') _byId(s)
    ], addRole: tr('خواهر'), roleOf: (_) => tr('خواهر'));
    _addStep(tr('مادر'), marriageHint, [mother],
        addRole: tr('مادر'), marriedIn: true, roleOf: (_) => tr('مادر'));
    _addStep(tr('همسر'), marriageHint, [spouse],
        addRole: tr('همسر'), marriedIn: true, roleOf: (_) => tr('همسر'));
    _addStep(tr('مادربزرگ پدری'), marriageHint, [paternalGM],
        addRole: tr('مادربزرگ پدری'), marriedIn: true, roleOf: (_) => tr('مادربزرگ پدری'));
  }

  Future<void> _checkApproved() async {
    try {
      final list =
          await ChatService.syncLatest('family_reports', 'famrep_cache', 'id');
      Map<String, dynamic>? best;
      for (final m in list) {
        if ('${m['ty']}' == 'famrep_done' && '${m['uid']}' == Session.myId) {
          final t = ((m['t'] ?? 0) as num).toInt();
          final bt = best == null
              ? 0
              : ((best['t'] ?? 0) as num).toInt();
          if (best == null || t > bt) best = m;
        }
      }
      if (best != null && mounted) {
        final ts = ((best['t'] ?? 0) as num).toInt();
        final d = DateTime.fromMillisecondsSinceEpoch(ts);
        setState(() {
          approved = true;
          approvedAt = FundRegistry.faJalaliDate(d);
        });
      }
    } catch (_) {}
  }

  Future<void> _submit() async {
    final reportItems = <Map<String, dynamic>>[];
    for (final s in steps) {
      for (final r in s.rels) {
        if (r.status == 'missing') {
          final nm = r.fix.text.trim();
          if (nm.isEmpty) continue;
          reportItems.add({
            'role': r.role,
            'name': nm,
            'st': 'add',
            if (s.marriedIn) 'father': r.fatherCtrl.text.trim(),
            if (s.marriedIn) 'mother': r.motherCtrl.text.trim(),
            if (s.marriedIn) 'tribe': r.tribe,
          });
          continue;
        }
        reportItems.add({
          'pid': r.pid,
          'role': r.role,
          'st': r.status,
          'fix': r.fix.text.trim(),
          if (s.marriedIn) 'name': r.curName,
          if (s.marriedIn) 'father': r.fatherCtrl.text.trim(),
          if (s.marriedIn) 'mother': r.motherCtrl.text.trim(),
          if (s.marriedIn) 'tribe': r.tribe,
        });
      }
      for (final a in s.additions) {
        reportItems.add({
          'role': a['role'] ?? s.addRole,
          'name': a['name'],
          'st': 'add',
        });
      }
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
    // پرچم به‌ازای هر شخص (اولین ورودِ خودِ او)
    await prefs.setBool('fam_done_${Session.myId}', true);
    await prefs.setBool('fam_done_$fk', true);
    try {
      await ChatService.post('famnotify', {
        'ty': 'fn',
        'id': 'fn_$now',
        'x': trf('گزارش شجره‌نامه از {0}', [me.displayName]),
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
                      Text(tr('گزارش شما برای مدیر ارسال شد'),
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                      Text(
                    tr('پس از بررسی و تأیید مدیر، اطلاع داده می‌شوید و می‌توانید نتیجه را در بخش «اطلاعات خانوار» ببینید. در همان بخش امکان گزارش دوباره هم هست.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Brand.textMuted, height: 1.9)),
                const SizedBox(height: 20),
                ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    child:       Text(tr('ورود به برنامه'))),
              ],
            ),
          ),
        ),
      );
    }

    final s = steps[cur];
    final progress = (cur + 1) / steps.length;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(trf('📋 اطلاعات خانوادگی — مرحله {0} از {1}', [cur + 1, steps.length])),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (approved)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: const Color(0xFFE7F6EC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF2E9E5B))),
              child: Text(
                  trf('✅ مدیر اطلاعات شما را تأیید و اعمال کرد ({0}). اگر نکته‌ای همچنان نادرست است، دوباره گزارش دهید.', [approvedAt]),
                  style: const TextStyle(
                      fontSize: 11.5, height: 1.8, color: Brand.navy)),
            ),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: const Color(0xFFE0DAD2),
              valueColor: const AlwaysStoppedAnimation(Brand.teal),
            ),
          ),
          const SizedBox(height: 14),
          Text(s.title,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Brand.navy)),
          const SizedBox(height: 6),
          Text(s.hint,
              style:
                  const TextStyle(fontSize: 11, height: 1.8, color: Brand.textMuted)),
          const SizedBox(height: 12),
          for (final r in s.rels) _relCard(s, r),
          const SizedBox(height: 6),
          _addBox(s),
          const SizedBox(height: 18),
          Row(
            children: [
              if (cur > 0)
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setState(() => cur--),
                    child:       Text(tr('مرحله قبل')),
                  ),
                ),
              if (cur > 0) const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Brand.navy,
                      padding: const EdgeInsets.symmetric(vertical: 13)),
                  onPressed: () {
                    if (cur < steps.length - 1) {
                      setState(() => cur++);
                    } else {
                      _submit();
                    }
                  },
                  child: Text(
                      cur < steps.length - 1 ? tr('مرحله بعد ←') : tr('ثبت و ارسال گزارش برای مدیر'),
                      style: const TextStyle(fontSize: 12.5)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _relCard(_Step s, _Rel r) {
    final missing = r.status == 'missing';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: r.status == 'ok'
                  ? const Color(0xFFE0DAD2)
                  : const Color(0xFFFFC9C0))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!missing)
            Row(
              children: [
                Expanded(
                  child: Text('${r.curName}  —  ${r.role}',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.check_circle_rounded,
                      size: 22,
                      color: r.status == 'ok'
                          ? const Color(0xFF2E9E5B)
                          : Colors.grey.shade300),
                  onPressed: () => setState(() => r.status = 'ok'),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.cancel_rounded,
                      size: 22,
                      color: r.status == 'fix'
                          ? Brand.coral
                          : Colors.grey.shade300),
                  onPressed: () => setState(() => r.status = 'fix'),
                ),
              ],
            ),
          if (missing)
            Text(trf('⛔ {0} در شجره‌نامه ثبت نشده — نام کامل را بنویسید', [r.role]),
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Brand.coral)),
          if (missing || r.status == 'fix') ...[
            const SizedBox(height: 6),
            TextField(
              controller: r.fix,
              decoration: InputDecoration(
                hintText: missing
                    ? trf('نام کامل {0}…', [r.role])
                    : trf('نام درست {0} را بنویسید…', [r.role]),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
          if (s.marriedIn) ...[
            const SizedBox(height: 8),
            TextField(
              controller: r.fatherCtrl,
              decoration: InputDecoration(
                labelText: trf('نام پدر {0}', [r.role]),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: r.motherCtrl,
              decoration: InputDecoration(
                labelText: trf('نام مادر {0}', [r.role]),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
            CheckboxListTile(
              value: r.tribe,
              contentPadding: EdgeInsets.zero,
              dense: true,
              title:       Text(tr('از طایفه میرمحمدخان است — در شجره‌نامه ثبت شود'),
                  style: TextStyle(fontSize: 11.5)),
              onChanged: (v) => setState(() => r.tribe = v ?? false),
            ),
          ],
        ],
      ),
    );
  }

  Widget _addBox(_Step s) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE0DAD2))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(trf('➕ افزودن/اصلاح در این مرحله ({0})', [s.addRole]),
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          for (final a in s.additions)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(
                      child: Text('• ${a['name']} — ${a['role']}',
                          style: const TextStyle(fontSize: 11))),
                  InkWell(
                    onTap: () => setState(() => s.additions.remove(a)),
                    child: const Icon(Icons.close_rounded,
                        size: 15, color: Brand.textMuted),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: s.addCtrl,
                  decoration:       InputDecoration(
                      hintText: tr('نام کامل…'),
                      isDense: true,
                      border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: Brand.teal,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 12)),
                icon: const Icon(Icons.person_add_rounded, size: 16),
                label:       Text(tr('افزودن'), style: TextStyle(fontSize: 11)),
                onPressed: () {
                  final nm = s.addCtrl.text.trim();
                  if (nm.isEmpty) return;
                  setState(() {
                    s.additions
                        .add({'name': nm, 'role': s.addRole});
                    s.addCtrl.clear();
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
