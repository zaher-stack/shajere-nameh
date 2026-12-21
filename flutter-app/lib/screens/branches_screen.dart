import 'package:flutter/material.dart';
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
      final kids = data.clans.where((x) => x.parent == c.id).toList();
      final anchor = c.anchor.isNotEmpty ? data.byId(c.anchor) : null;
      final widgets = <Widget>[
        Card(
          margin: EdgeInsets.fromLTRB(8.0 + depth * 12, 6, 8, 0),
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
                    Expanded(
                      child: Text(
                        c.name,
                        style: TextStyle(
                          fontSize: depth == 0 ? 17 : 15,
                          fontWeight: FontWeight.bold,
                          color: depth == 0
                              ? const Color(0xFF1D3557)
                              : Colors.black87,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded,
                        size: 20, color: Colors.black38),
                  ],
                ),
                if (anchor != null)
                  TextButton.icon(
                    icon: const Icon(Icons.person, size: 16),
                    label: Text('جدّ این شاخه: ${displayNameFor(anchor, myId: Session.myId, isAdmin: Session.isAdmin)}'),
                    onPressed: () => openView(context, PersonScreen(personId: anchor.id)),
                  ),
                if (c.desc.isNotEmpty)
                  Text(c.desc, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Chip(
                      label: Text('${data.memberCount(c.id)} نفر'),
                      visualDensity: VisualDensity.compact,
                    ),
                    const SizedBox(width: 6),
                    if (c.council != null)
                      const Chip(
                        label: Text('شورا: تعیین‌شده'),
                        visualDensity: VisualDensity.compact,
                      ),
                    const Spacer(),
                    const Text('جزئیات آماری ›',
                        style:
                            TextStyle(fontSize: 10.5, color: Colors.black38)),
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
        title: const Text('شاخه‌های طایفه')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'طایفه‌ی میر محمد خان — شاخه‌های فرزندان سلیمان بگ کنده سوره '
              '(از بزرگ به کوچک) و زیرشاخه‌ها',
              style: TextStyle(color: Colors.grey),
            ),
          ),
          ...all,
        ],
      ),
    );
  }
}
