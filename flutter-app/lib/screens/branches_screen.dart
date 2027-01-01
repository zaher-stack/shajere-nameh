import 'package:flutter/material.dart';
import '../i18n.dart';
import '../view_scope.dart';
import '../data.dart';
import '../privacy.dart';
import '../session.dart';
import 'person_screen.dart';
import '../stats_sheets.dart';

class BranchesScreen extends StatelessWidget {
  const BranchesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final roots = data.clans.where((c) => c.parent == null).toList();

    List<Widget> buildClan(SubClan c, int depth) {
      final kids = data.clans.where((x) => x.parent == c.id).toList()
        // ترتیب پسران: از بزرگ به کوچک دقیقاً بر اساس سال تولدِ جدّ هر شاخه
        ..sort((a, b) {
          final pa = a.anchor.isNotEmpty ? data.byId(a.anchor) : null;
          final pb = b.anchor.isNotEmpty ? data.byId(b.anchor) : null;
          final ea = pa == null ? 1 << 30 : AppData.birthYearOrder(pa);
          final eb = pb == null ? 1 << 30 : AppData.birthYearOrder(pb);
          final r = ea.compareTo(eb);
          return r != 0 ? r : a.id.compareTo(b.id);
        });
      final anchor = c.anchor.isNotEmpty ? data.byId(c.anchor) : null;
      // رنگ‌بندی بر اساس عمق تا شاخه‌ها از هم قابل تفکیک باشند
      final bg = depth == 0
          ? const Color(0xFF1D3557)
          : depth == 1
              ? Colors.white
              : Colors.white;
      final side = depth == 0
          ? const Color(0xFF1D3557)
          : depth == 1
              ? const Color(0xFF2A9D8F)
              : const Color(0xFFE8E2D8);
      final titleColor = depth == 0
          ? Colors.white
          : depth == 1
              ? const Color(0xFF1D3557)
              : Colors.black87;
      final subColor = depth == 0 ? Colors.white70 : Colors.grey;
      final widgets = <Widget>[
        Card(
          margin: EdgeInsets.fromLTRB(8.0 + depth * 12, 6, 8, 0),
          color: bg,
          elevation: depth == 0 ? 3 : 1.5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
                color: side, width: depth == 0 ? 0 : (depth == 1 ? 1.6 : 1)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showBranchStatsSheet(context, c),
            child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // نشان عمق رنگی — تفکیک سریع شاخه‌ها
                    Container(
                      width: 8,
                      height: 22,
                      margin: const EdgeInsets.only(left: 8),
                      decoration: BoxDecoration(
                        color: depth == 0
                            ? const Color(0xFF2A9D8F)
                            : depth == 1
                                ? const Color(0xFF457B9D)
                                : const Color(0xFFBFE3DE),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        c.displayName,
                        style: TextStyle(
                          fontSize: depth == 0 ? 17 : 15,
                          fontWeight: FontWeight.bold,
                          color: titleColor,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_left_rounded,
                        size: 20,
                        color: depth == 0 ? Colors.white54 : Colors.black38),
                  ],
                ),
                if (anchor != null)
                  TextButton(
                    onPressed: () => openView(context, PersonScreen(personId: anchor.id)),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      tr('دیدین پروفایل اون'),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: depth == 0 ? Colors.white70 : Colors.black54,
                      ),
                    ),
                  ),
                if (c.desc.isNotEmpty)
                  Text(c.displayDesc,
                      style: TextStyle(fontSize: 12, color: subColor)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Chip(
                      label: Text(trf('{0} نفر', [data.memberCount(c.id)])),
                      visualDensity: VisualDensity.compact,
                      backgroundColor:
                          depth == 0 ? Colors.white.withOpacity(0.16) : null,
                    ),
                    const SizedBox(width: 6),
                    if (c.council != null)
                      Chip(
                        label:       Text(tr('شورا: تعیین‌شده')),
                        visualDensity: VisualDensity.compact,
                        backgroundColor:
                            depth == 0 ? Colors.white.withOpacity(0.16) : null,
                      ),
                    const Spacer(),
                    Text(tr('جزئیات آماری ›'),
                        style: TextStyle(
                            fontSize: 10.5,
                            color: depth == 0
                                ? Colors.white60
                                : Colors.black38)),
                  ],
                ),
              ],
            ),
            ),
          ),
        ),
      ];
      for (final k in kids) {
        widgets.addAll(buildClan(k, depth + 1));
      }
      return widgets;
    }

    final all = <Widget>[];
    for (final r in roots) {
      all.addAll(buildClan(r, 0));
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title:       Text(tr('شاخه‌های طایفه'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(10, 10, 10, 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF4F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF2A9D8F).withOpacity(0.35)),
            ),
            child:       Text(
              tr('شاخه‌های رسمی طایفه دقیقاً بر اساس پسران دارای فرزندِ «سلیمان بگ کنده سوره» (۸ پسر) به همراه شاخهٔ «X هواره خول» محاسبه می‌شوند. «میر محمد خان» و «سلیمان بگ» اجداد اصلی‌اند و شاخه محسوب نمی‌شوند.'),
              style: TextStyle(fontSize: 11.5, height: 1.7, fontWeight: FontWeight.w600),
            ),
          ),
                Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              tr('طایفه‌ی میر محمد خان — شاخه‌های فرزندان سلیمان بگ کنده سوره ') +
              tr('(از بزرگ به کوچک) و زیرشاخه‌ها'),
              style: TextStyle(color: Colors.grey),
            ),
          ),
          ...all,
        ],
      ),
    );
  }
}
