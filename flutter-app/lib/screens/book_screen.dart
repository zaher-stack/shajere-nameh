import 'package:flutter/material.dart';
import '../i18n.dart';
import '../view_scope.dart';
import '../data.dart';
import '../privacy.dart';
import '../session.dart';
import 'person_screen.dart';

class BookScreen extends StatelessWidget {
  const BookScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final clans = data.clans;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title:       Text(tr('📖 نمای کتاب شجره‌نامه'))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
                Text(
            tr('خلاصه‌ی شاخه‌ها برای ساخت کتاب خانوادگی'),
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 8),
          for (final c in clans)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    if (c.anchor.isNotEmpty && data.byId(c.anchor) != null) ...[
                      Text(
                        trf('جدّ این شاخه: {0}', [displayNameFor(data.byId(c.anchor)!, myId: Session.myId, isAdmin: Session.isAdmin)]),
                        style: const TextStyle(fontSize: 13),
                      ),
                      if (data.byId(c.anchor)!.bio.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            data.byId(c.anchor)!.bio.length > 300
                                ? '${data.byId(c.anchor)!.bio.substring(0, 300)}…'
                                : data.byId(c.anchor)!.bio,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black87),
                          ),
                        ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Chip(
                          label: Text(trf('{0} نفر زیرمجموعه‌ی خونی', [data.memberCount(c.id)])),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(width: 8),
                        if (c.anchor.isNotEmpty && data.byId(c.anchor) != null)
                          TextButton(
                            onPressed: () => openView(
                                context,
                                PersonScreen(personId: c.anchor)),
                            child:       Text(tr('صفحه‌ی جد')),
                          ),
                      ],
                    ),
                    if (c.desc.isNotEmpty)
                      Text(c.desc,
                          style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
