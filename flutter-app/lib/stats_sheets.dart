import 'package:flutter/material.dart';
import 'i18n.dart';
import 'data.dart';
import 'privacy.dart';
import 'theme.dart';
import 'view_scope.dart';
import 'session.dart';
import 'screens/person_screen.dart';

// ─── عناصر نموداری مشترک ───────────────────────────────────────────────

const _cMale = Color(0xFF2A9D8F);
const _cFemale = Color(0xFFE57393);
const _cLive = Color(0xFF43AA8B);
const _cDead = Color(0xFF9D6B76);
const _cTotal = Color(0xFF457B9D);
const _cOther = Color(0xFFB08968);

String _fa(int n) => '$n'
    .replaceAll('0', '۰')
    .replaceAll('1', '۱')
    .replaceAll('2', '۲')
    .replaceAll('3', '۳')
    .replaceAll('4', '۴')
    .replaceAll('5', '۵')
    .replaceAll('6', '۶')
    .replaceAll('7', '۷')
    .replaceAll('8', '۸')
    .replaceAll('9', '۹');

Widget _tile(String value, String label, Color color) {
  return Container(
    width: 104,
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
    decoration: BoxDecoration(
      color: color.withOpacity(0.10),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: color.withOpacity(0.35)),
    ),
    child: Column(
      children: [
        Text(_fa(int.parse(value)),
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.bold, color: color)),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
      ],
    ),
  );
}

/// نوار افقی با درصد و تعداد — راست‌چین (پرشدن از سمت راست)
Widget _bar(String label, int value, int total, Color color) {
  final pct = total > 0 ? (value * 100 / total).round() : 0;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox(
            width: 62,
            child: Text(label,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
        const SizedBox(width: 6),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              children: [
                Container(height: 20, color: Colors.black.withOpacity(0.07)),
                FractionallySizedBox(
                  alignment: Alignment.centerRight,
                  widthFactor: total > 0
                      ? (value / total).clamp(0.0, 1.0).toDouble()
                      : 0,
                  child: Container(height: 20, color: color),
                ),
                Positioned(
                  right: 8,
                  top: 2,
                  child: Text('٪${_fa(pct)}',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white70)),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
            width: 74,
            child: Text(trf('{0} نفر', [_fa(value)]),
                textAlign: TextAlign.left,
                style: const TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.bold))),
      ],
    ),
  );
}

Widget _sectionTitle(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(t,
          style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1D3557))),
    );

void _showSheet(BuildContext context, String title, String subtitle,
    List<Widget> children) {
  showModalBottomSheet(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => SafeArea(
      top: true,
      bottom: true,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                      color: Brand.teal.withOpacity(0.13),
                      borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.bar_chart_rounded,
                      color: Brand.teal, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 15.5, fontWeight: FontWeight.bold)),
                      if (subtitle.isNotEmpty)
                        Text(subtitle,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.black54)),
                    ],
                  ),
                ),
              ],
            ),
            ...children,
          ],
        ),
      ),
    ),
  );
}

// ─── آمار نوه‌های میرمحمدخان (روی چیپ) ────────────────────────────────

void showPaternalStatsSheet(BuildContext context) {
  final data = AppData.instance;
  final ids = data.paternalIdSet();
  final people = ids
      .map((id) => data.persons[id])
      .whereType<Person>()
      .toList(growable: false);
  final s = AppData.personStats(people);
  _showSheet(
    context,
    tr('نوهٔ میرمحمدخان'),
    tr('آمار زن/مرد و زنده/فوتیِ زنجیرهٔ پدری تا میرمحمد خان'),
    [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _tile('${s['total']}', tr('کل نوه‌ها'), _cTotal),
          _tile('${s['male']}', tr('مرد'), _cMale),
          _tile('${s['female']}', tr('زن'), _cFemale),
          _tile('${s['live']}', tr('زنده'), _cLive),
          _tile('${s['dead']}', tr('فوتی'), _cDead),
          if ((s['other'] ?? 0) > 0) _tile('${s['other']}', tr('نامشخص'), _cOther),
        ],
      ),
      _sectionTitle(tr('ترکیب جنسیت')),
      _bar(tr('مرد'), s['male'] ?? 0, s['total'] ?? 0, _cMale),
      _bar(tr('زن'), s['female'] ?? 0, s['total'] ?? 0, _cFemale),
      if ((s['other'] ?? 0) > 0)
        _bar(tr('نامشخص'), s['other'] ?? 0, s['total'] ?? 0, _cOther),
      _sectionTitle(tr('زنده و فوتی')),
      _bar(tr('زنده'), s['live'] ?? 0, s['total'] ?? 0, _cLive),
      _bar(tr('فوتی'), s['dead'] ?? 0, s['total'] ?? 0, _cDead),
    ],
  );
}

// ─── آمار هر نسل (روی چیپ «تا میرمحمدخان») ────────────────────────────

void showGenerationStatsSheet(BuildContext context) {
  final data = AppData.instance;
  final groups = <int, List<Person>>{};
  var maxD = 0;
  for (final p in data.persons.values) {
    final d = p.rootDistance;
    if (d == null || d <= 0) continue;
    groups.putIfAbsent(d, () => []).add(p);
    if (d > maxD) maxD = d;
  }
  final keys = groups.keys.toList()..sort();
  //จำนวน «کل افراد دارای نسل» = همان موتور «نوهٔ میرمحمدخان» روی صفحهٔ
  //اصلی (paternalCount) — یک منبع و یک عدد، گمراه‌کننده نباشد.
  final grand = data.paternalCount;
  // نسل فعلی کاربر (فردی که شیت را باز کرده) — فقط این نسل رنگ مشخص دارد.
  final myGen = data.byId(Session.myId)?.rootDistance ?? 0;
  final rows = <Widget>[];
  for (final d in keys) {
    final g = groups[d]!;
    final st = AppData.personStats(g);
    final isMine = myGen > 0 && d == myGen;
    // فقط نسل فرد رنگ مشخص دارد؛ بقیه خنثی (رنگ واحد، نه رنگی‌رنگی).
    final genColor = isMine ? Brand.teal : const Color(0xFF5A6472);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(trf('نسل {0}', [_fa(d)]),
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: genColor)),
            if (isMine) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                    color: Brand.teal.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(6)),
                child:       Text(tr('این شما'),
                    style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: Brand.teal)),
              ),
            ],
            const Spacer(),
            Text(trf('{0} نفر', [_fa(g.length)]),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: genColor)),
          ],
        ),
        const SizedBox(height: 3),
        ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: Stack(
            children: [
              Container(height: 14, color: Colors.black.withOpacity(0.06)),
              FractionallySizedBox(
                alignment: Alignment.centerRight,
                widthFactor: maxD > 0 && keys.isNotEmpty
                    ? (g.length / keys
                            .map((k) => groups[k]!.length)
                            .reduce((a, b) => a > b ? a : b))
                        .clamp(0.0, 1.0)
                        .toDouble()
                    : 0,
                child: Container(height: 14, color: genColor),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(
            trf('مرد {0} · زن {1} · زنده {2} · فوتی {3}', [_fa(st['male']!), _fa(st['female']!), _fa(st['live']!), _fa(st['dead']!)]),
            style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
      ],
    );
    // کادر رنگی که نسل فرد را در بین نسل‌ها جدا و تفکیک می‌کند
    rows.add(
      isMine
          ? Container(
              margin: const EdgeInsets.symmetric(vertical: 5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                  color: Brand.teal.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: Brand.teal.withOpacity(0.45), width: 1.2)),
              child: body)
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: body),
    );
  }
  _showSheet(
    context,
    tr('آمار نسل‌ها'),
    tr('تعداد هر نسل با جزئیات زن/مرد و زنده/فوتی'),
    [
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _tile('${keys.length}', tr('تعداد نسل‌ها'), _cTotal),
          _tile('$grand', tr('کل افراد دارای نسل'), _cMale),
          _tile('${data.clans.length}', tr('شاخه‌های خاندان'), _cOther),
        ],
      ),
      _sectionTitle(tr('هر نسل')),
      ...rows,
    ],
  );
}

// ─── جزئیات یک شاخه (روی هر کارت در صفحهٔ شاخه‌ها) ────────────────────

void showBranchStatsSheet(BuildContext context, SubClan c) {
  final data = AppData.instance;
  // منبع واحد آمار: دقیقاً همان اعضای خط پدری (subClanId) که در memberCount()
  // و صفحهٔ شاخه‌ها شمرده می‌شوند تا هیچ مغایرتی بین کارت و جزئیات نباشد.
  final people = data.persons.values
      .where((p) => p.subClanId == c.id)
      .toList(growable: false);
  final s = AppData.personStats(people);

  // بسامد فامیلی‌ها / شهرت‌ها
  final tally = AppData.surnameTally(people)
    ..removeWhere((k, v) => v <= 0);
  final top = tally.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final top12 = top.take(12).toList();
  final rest = top.length - top12.length;

  // زیرشاخه‌های مستقیم
  final kids = data.clans.where((x) => x.parent == c.id).toList();

  _showSheet(
    context,
    c.displayName,
    c.anchor.isNotEmpty ? tr('جزئیات زیرمجموعهٔ این شاخه') : tr('جزئیات این شاخه'),
    [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _tile('${s['total']}', tr('کل نفر'), _cTotal),
          _tile('${s['male']}', tr('آقا'), _cMale),
          _tile('${s['female']}', tr('خانم'), _cFemale),
          _tile('${s['live']}', tr('زنده'), _cLive),
          _tile('${s['dead']}', tr('فوتی'), _cDead),
          if ((s['other'] ?? 0) > 0) _tile('${s['other']}', tr('نامشخص'), _cOther),
        ],
      ),
      _sectionTitle(tr('نمودار جنسیت')),
      _bar(tr('آقا'), s['male'] ?? 0, s['total'] ?? 0, _cMale),
      _bar(tr('خانم'), s['female'] ?? 0, s['total'] ?? 0, _cFemale),
      if ((s['other'] ?? 0) > 0)
        _bar(tr('نامشخص'), s['other'] ?? 0, s['total'] ?? 0, _cOther),
      _sectionTitle(tr('نمودار زنده/فوتی')),
      _bar(tr('زنده'), s['live'] ?? 0, s['total'] ?? 0, _cLive),
      _bar(tr('فوتی'), s['dead'] ?? 0, s['total'] ?? 0, _cDead),
      if (top12.isNotEmpty) ...[
        _sectionTitle(tr('فامیلی‌ها و شهرت‌ها')),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final e in top12)
              Chip(
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFFEAF4F2),
                side: const BorderSide(color: Color(0xFFBFE3DE)),
                label: Text('${e.key} (${_fa(e.value)})',
                    style: const TextStyle(fontSize: 11.5)),
              ),
            if (rest > 0)
              Chip(
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFFF4F1EC),
                label: Text(trf('+{0} فامیلی دیگر', [_fa(rest)]),
                    style: const TextStyle(fontSize: 11)),
              ),
          ],
        ),
      ],
      // — روستاها/آبادی‌های این شاخه (با توضیح طایفه و لینک پروفایل نیا) —
      ..._villageSection(people, context),
      if (kids.isNotEmpty) ...[
        _sectionTitle(tr('زیرشاخه‌های مستقیم')),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final k in kids)
              Chip(
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFFFFE9D6),
                label: Text(k.name,
                    style: const TextStyle(fontSize: 11.5)),
              ),
          ],
        ),
      ],
    ],
  );
}

// ─── روستاها/آبادی‌های یک شاخه ─────────────────────────────────────────

List<Widget> _villageSection(List<Person> people, BuildContext context) {
  final byV = <String, List<Person>>{};
  for (final p in people) {
    final v = p.birthPlace.trim();
    if (v.isEmpty) continue;
    byV.putIfAbsent(v, () => <Person>[]).add(p);
  }
  if (byV.isEmpty) return const [];
  final entries = byV.entries.toList()
    ..sort((a, b) => b.value.length.compareTo(a.value.length));
  return [
    _sectionTitle(tr('روستاها و آبادی‌ها')),
          Padding(
      padding: EdgeInsets.only(bottom: 6),
      child: Text(tr('برای دیدن توضیح طایفه و نیای هر روستا، روی آن بزنید'),
          style: TextStyle(fontSize: 10.5, color: Colors.black45)),
    ),
    Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        for (final e in entries)
          ActionChip(
            visualDensity: VisualDensity.compact,
            backgroundColor: const Color(0xFFFDF6E9),
            side: const BorderSide(color: Color(0xFFEAD9B5)),
            avatar: const Icon(Icons.place_rounded,
                size: 15, color: Color(0xFFB45309)),
            label: Text('${soraniIfCkb(e.key)} (${_fa(e.value.length)})',
                style: const TextStyle(fontSize: 11.5)),
            onPressed: () => _showVillageSheet(context, e.key, e.value),
          ),
      ],
    ),
  ];
}

Person? _villageAncestor(String village, List<Person> villagers) {
  // ۱) فردی که نامش شامل نام روستاست (مثل «آغال بگ دارینه»، «عبدالله بگ بلکه»)
  for (final p in villagers) {
    if (p.name.contains(village)) return p;
  }
  // ۲) در نبود چنین فردی: مرد فوت‌شدهٔ دارای بیشترین فرزند در همین روستا
  final data = AppData.instance;
  Person? best;
  var bestKids = -1;
  for (final p in villagers) {
    if (!p.deceased || p.gender != 'Male') continue;
    final n = data.persons.values
        .where((x) => x.fatherId == p.id)
        .length;
    if (n > bestKids) {
      bestKids = n;
      best = p;
    }
  }
  return best;
}

void _showVillageSheet(
    BuildContext context, String village, List<Person> villagers) {
  final s = AppData.personStats(villagers);
  final tally = AppData.surnameTally(villagers)
    ..removeWhere((k, v) => v <= 0);
  final top = tally.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final top5 = top.take(5).toList();
  final ancestor = _villageAncestor(village, villagers);

  final children = <Widget>[
    const SizedBox(height: 12),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _tile('${s['total']}', tr('کل نفر'), _cTotal),
        _tile('${s['male']}', tr('آقا'), _cMale),
        _tile('${s['female']}', tr('خانم'), _cFemale),
        _tile('${s['live']}', tr('زنده'), _cLive),
        _tile('${s['dead']}', tr('فوتی'), _cDead),
      ],
    ),
    if (top5.isNotEmpty) ...[
      _sectionTitle(tr('شهرت‌های شاخص')),
      Wrap(
        spacing: 7,
        runSpacing: 7,
        children: [
          for (final e in top5)
            Chip(
              visualDensity: VisualDensity.compact,
              backgroundColor: const Color(0xFFEAF4F2),
              side: const BorderSide(color: Color(0xFFBFE3DE)),
              label: Text('${e.key} (${_fa(e.value)})',
                  style: const TextStyle(fontSize: 11.5)),
            ),
        ],
      ),
    ],
    _sectionTitle(tr('توضیح طایفه')),
    Text(
      ancestor != null
          ? trf('اهالی «{0}» در این شاخه از نوادگان {1} هستند. برای دیدن واضع روستا و نوادگانش، روی دکمهٔ زیر بزنید.', [village, displayNameFor(ancestor, myId: Session.myId, isAdmin: Session.isAdmin)])
          : trf('اهالی «{0}» در همین شاخه ثبت شده‌اند؛ نیای مشخصی برای این روستا شناسایی نشد.', [village]),
      style: const TextStyle(fontSize: 12, height: 1.8),
    ),
  ];
  if (ancestor != null) {
    children.add(const SizedBox(height: 10));
    children.add(ElevatedButton.icon(
      icon: const Icon(Icons.person_rounded, size: 17),
      label: Text(
          trf('مشاهدهٔ پروفایل {0}', [displayNameFor(ancestor, myId: Session.myId, isAdmin: Session.isAdmin)])),
      onPressed: () {
        // بستن هر دو لایهٔ شیت (روستا + آمار) تا پروفایل نیا
        // زیر شیت آمار گم نشود (openView روی پشتهٔ ViewScope می‌نشیند)
        Navigator.pop(context); // شیت روستا
        Navigator.pop(context); // شیت آمار
        openView(context, PersonScreen(personId: ancestor.id));
      },
    ));
  }

  _showSheet(
    context,
    trf('روستای {0}', [village]),
    trf('{0} نفر از این روستا در این شاخه', [_fa(villagers.length)]),
    children,
  );
}
