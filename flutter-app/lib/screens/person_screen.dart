import 'package:flutter/material.dart';
import '../data.dart';
import '../engine.dart';
import '../invite_sheet.dart';
import '../session.dart';
import '../theme.dart';
import 'card_screen.dart';
import 'relation_screen.dart';

class PersonScreen extends StatelessWidget {
  final String personId;
  const PersonScreen({super.key, required this.personId});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final p = data.byId(personId);
    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('شخص')),
        body: const Center(child: Text('یافت نشد')),
      );
    }
    final clan = p.subClanId != null ? data.clanById(p.subClanId!) : null;
    final paternal = lineageToRootPaternal(p);
    final maternal = paternal == null ? lineageToRootMaternal(p) : null;

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: Brand.gradient,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 40, 16, 22),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_forward_rounded,
                          color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                CircleAvatar(
                  radius: 38,
                  backgroundColor: Colors.white.withOpacity(0.2),
                  child: Text(
                    p.displayName.characters.first,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  p.displayName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  data.describe(p),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    if (p.deceased)
                      _badge('مرحوم', Colors.white24),
                    if (p.gender.isNotEmpty)
                      _badge(p.gender == 'Male' ? 'مرد' : 'زن', Colors.white24),
                    if (p.rootDistance != null)
                      _badge('${p.rootDistance} نسل تا میر محمد خان',
                          Colors.white24),
                    if (clan != null) _badge('شاخه‌ی ${clan.name}', Colors.white24),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (p.profession.isNotEmpty || p.bio.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (p.profession.isNotEmpty)
                      Row(
                        children: [
                          const Icon(Icons.work_rounded,
                              size: 18, color: Brand.teal),
                          const SizedBox(width: 8),
                          Text(p.profession,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                        ],
                      ),
                    if (p.bio.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(p.bio, style: const TextStyle(height: 1.9)),
                    ],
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
                  const Row(
                    children: [
                      Icon(Icons.contact_phone_rounded,
                          size: 18, color: Brand.coral),
                      SizedBox(width: 8),
                      Text('اطلاعات تماس',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (Session.isAdmin) ...[
                    if (p.mobile.isNotEmpty)
                      _infoRow(Icons.phone_rounded, p.mobile),
                    if (p.address.isNotEmpty)
                      _infoRow(Icons.location_on_rounded, p.address),
                    if (p.mobile.isEmpty && p.address.isEmpty)
                      const Text('ثبت نشده',
                          style: TextStyle(color: Brand.textMuted)),
                    const SizedBox(height: 8),
                    const Text(
                      'این اطلاعات محرمانه است؛ فقط برای مدیر خانواده',
                      style: TextStyle(fontSize: 10.5, color: Brand.textMuted),
                    ),
                  ] else
                    const Text(
                      'اطلاعات تماس فقط برای مدیر خانواده نمایش داده می‌شود.',
                      style: TextStyle(fontSize: 11, color: Brand.textMuted),
                    ),
                ],
              ),
            ),
          ),
          if (paternal != null && paternal.length > 1)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.account_tree_rounded,
                            size: 18, color: Brand.navy),
                        SizedBox(width: 8),
                        Text('مسیر نیاکان تا میر محمد خان (شجره‌ی پدری)',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 4,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < paternal.length; i++) ...[
                          if (i > 0)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 2),
                              child: Text('←',
                                  style: TextStyle(color: Brand.coral)),
                            ),
                          ActionChip(
                            label: Text(
                                data.byId(paternal[i])?.displayName ??
                                    paternal[i],
                                style: const TextStyle(fontSize: 11.5)),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      PersonScreen(personId: paternal[i])),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (maternal != null && maternal.length > 1)
            Card(
              color: const Color(0xFFFFF6E5),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.family_restroom_rounded,
                            size: 16, color: Brand.coral),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'اتصال این شخص به میر محمد خان از طریق شجره‌ی مادری است:',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 4,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < maternal.length; i++) ...[
                          if (i > 0)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 2),
                              child: Text('←',
                                  style: TextStyle(
                                      color: Brand.coral, fontSize: 11)),
                            ),
                          ActionChip(
                            label: Text(
                                data.byId(maternal[i])?.displayName ??
                                    maternal[i],
                                style: const TextStyle(fontSize: 10.5)),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      PersonScreen(personId: maternal[i])),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Row(
                      children: [
                        Icon(Icons.family_restroom_rounded,
                            size: 18, color: Brand.teal),
                        SizedBox(width: 8),
                        Text('خانواده',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  if (p.fatherId.isNotEmpty && data.byId(p.fatherId) != null)
                    _relTile(context, Icons.person_rounded, 'پدر',
                        data.byId(p.fatherId)!),
                  if (p.motherId.isNotEmpty && data.byId(p.motherId) != null)
                    _relTile(context, Icons.person_rounded, 'مادر',
                        data.byId(p.motherId)!),
                  if (p.partnerId.isNotEmpty && data.byId(p.partnerId) != null)
                    _relTile(context, Icons.favorite_rounded, 'همسر',
                        data.byId(p.partnerId)!),
                  for (final kid in data.childrenIds(p.id))
                    if (data.byId(kid) != null)
                      _relTile(context, Icons.child_care_rounded, 'فرزند',
                          data.byId(kid)!),
                  for (final sid in data.siblingsIds(p.id).take(25))
                    if (data.byId(sid) != null)
                      _relTile(
                          context,
                          Icons.people_rounded,
                          data.byId(sid)!.gender == 'Female'
                              ? 'خواهر'
                              : 'برادر',
                          data.byId(sid)!),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Brand.coral),
                    icon: const Icon(Icons.card_giftcard_rounded),
                    label: const Text('ساخت کد دعوت برای این شخص'),
                    onPressed: () => showInviteSheet(context, p),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.badge_rounded),
                        label: const Text('شناسنامه'),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => CardScreen(personId: p.id)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Brand.coral),
                        icon: const Icon(Icons.link_rounded),
                        label: const Text('محاسبه‌ی نسبت'),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => RelationScreen(initialA: p.id)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _badge(String text, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text,
          style: const TextStyle(color: Colors.white, fontSize: 11)),
    );
  }

  Widget _infoRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Brand.textMuted),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  Widget _relTile(
      BuildContext context, IconData icon, String label, Person rel) {
    return ListTile(
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: Brand.teal.withOpacity(0.12),
        child: Icon(icon, size: 18, color: Brand.navy),
      ),
      title: Text(rel.displayName,
          style: const TextStyle(
              fontWeight: FontWeight.bold, fontSize: 13.5)),
      subtitle: Text(label, style: const TextStyle(fontSize: 11)),
      trailing: const Icon(Icons.chevron_left_rounded,
          color: Brand.textMuted),
      onTap: () => showModalBottomSheet(
        context: context,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Text(rel.displayName,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.person_rounded, color: Brand.navy),
                title: const Text('دیدن مشخصات'),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => PersonScreen(personId: rel.id)),
                  );
                },
              ),
              ListTile(
                leading:
                    const Icon(Icons.card_giftcard_rounded, color: Brand.coral),
                title: const Text('ساخت کد دعوت'),
                subtitle: const Text('کد + QR برای دعوت این فرد',
                    style: TextStyle(fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  showInviteSheet(context, rel);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
