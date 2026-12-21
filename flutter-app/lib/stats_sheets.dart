import 'package:flutter/material.dart';
import 'data.dart';
import 'theme.dart';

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
            child: Text('${_fa(value)} نفر',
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
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => SafeArea(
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
    'نوهٔ میرمحمدخان',
    'آمار زن/مرد و زنده/فوتیِ زنجیرهٔ پدری تا میرمحمد خان',
    [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _tile('${s['total']}', 'کل نوه‌ها', _cTotal),
          _tile('${s['male']}', 'مرد', _cMale),
          _tile('${s['female']}', 'زن', _cFemale),
          _tile('${s['live']}', 'زنده', _cLive),
          _tile('${s['dead']}', 'فوتی', _cDead),
          if ((s['other'] ?? 0) > 0) _tile('${s['other']}', 'نامشخص', _cOther),
        ],
      ),
      _sectionTitle('ترکیب جنسیت'),
      _bar('مرد', s['male'] ?? 0, s['total'] ?? 0, _cMale),
      _bar('زن', s['female'] ?? 0, s['total'] ?? 0, _cFemale),
      if ((s['other'] ?? 0) > 0)
        _bar('نامشخص', s['other'] ?? 0, s['total'] ?? 0, _cOther),
      _sectionTitle('زنده و فوتی'),
      _bar('زنده', s['live'] ?? 0, s['total'] ?? 0, _cLive),
      _bar('فوتی', s['dead'] ?? 0, s['total'] ?? 0, _cDead),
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
  var grand = 0;
  final rows = <Widget>[];
  for (final d in keys) {
    final g = groups[d]!;
    grand += g.length;
    final st = AppData.personStats(g);
    rows.add(Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('نسل ${_fa(d)}',
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.bold)),
              const Spacer(),
              Text('${_fa(g.length)} نفر',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Brand.teal)),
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
                  child: Container(height: 14, color: _cTotal),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
              'مرد ${_fa(st['male']!)} · زن ${_fa(st['female']!)} · زنده ${_fa(st['live']!)} · فوتی ${_fa(st['dead']!)}',
              style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
        ],
      ),
    ));
  }
  _showSheet(
    context,
    'آمار نسل‌ها',
    'تعداد هر نسل با جزئیات زن/مرد و زنده/فوتی',
    [
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _tile('${keys.length}', 'تعداد نسل‌ها', _cTotal),
          _tile('$grand', 'کل افراد دارای نسل', _cMale),
        ],
      ),
      _sectionTitle('هر نسل'),
      ...rows,
    ],
  );
}

// ─── جزئیات یک شاخه (روی هر کارت در صفحهٔ شاخه‌ها) ────────────────────

void showBranchStatsSheet(BuildContext context, SubClan c) {
  final data = AppData.instance;
  Set<String> ids;
  if (c.anchor.isNotEmpty) {
    ids = data.subtreeIds(c.anchor);
  } else {
    ids = data.persons.values
        .where((p) => p.subClanId == c.id)
        .map((p) => p.id)
        .toSet();
  }
  final people = ids
      .map((id) => data.persons[id])
      .whereType<Person>()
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
    c.name,
    c.anchor.isNotEmpty ? 'جزئیات زیرمجموعهٔ این شاخه' : 'جزئیات این شاخه',
    [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _tile('${s['total']}', 'کل نفر', _cTotal),
          _tile('${s['male']}', 'آقا', _cMale),
          _tile('${s['female']}', 'خانم', _cFemale),
          _tile('${s['live']}', 'زنده', _cLive),
          _tile('${s['dead']}', 'فوتی', _cDead),
          if ((s['other'] ?? 0) > 0) _tile('${s['other']}', 'نامشخص', _cOther),
        ],
      ),
      _sectionTitle('نمودار جنسیت'),
      _bar('آقا', s['male'] ?? 0, s['total'] ?? 0, _cMale),
      _bar('خانم', s['female'] ?? 0, s['total'] ?? 0, _cFemale),
      if ((s['other'] ?? 0) > 0)
        _bar('نامشخص', s['other'] ?? 0, s['total'] ?? 0, _cOther),
      _sectionTitle('نمودار زنده/فوتی'),
      _bar('زنده', s['live'] ?? 0, s['total'] ?? 0, _cLive),
      _bar('فوتی', s['dead'] ?? 0, s['total'] ?? 0, _cDead),
      if (top12.isNotEmpty) ...[
        _sectionTitle('فامیلی‌ها و شهرت‌ها'),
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
                label: Text('+${_fa(rest)} فامیلی دیگر',
                    style: const TextStyle(fontSize: 11)),
              ),
          ],
        ),
      ],
      if (kids.isNotEmpty) ...[
        _sectionTitle('زیرشاخه‌های مستقیم'),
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
