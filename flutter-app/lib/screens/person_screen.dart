import 'package:flutter/material.dart';
import '../data.dart';
import '../engine.dart';
import '../invite_sheet.dart';
import '../session.dart';
import '../theme.dart';
import 'admin_panel_screen.dart' show reportPersonProblem;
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
    final purePaternal = lineageToRootPaternal(p);
    final line = purePaternal ?? bestLineage(p);
    final maternal = purePaternal == null ? lineageToRootMaternal(p) : null;
    final momLinks = line != null ? maternalLinksIn(line) : 0;

    return Scaffold(
      bottomNavigationBar: _ActionBar(person: p),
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
                    if (p.deceased) _badge('مرحوم', Colors.white24),
                    if (p.gender.isNotEmpty)
                      _badge(p.gender == 'Male' ? 'مرد' : 'زن', Colors.white24),
                    if (p.rootDistance != null)
                      _badge('${p.rootDistance} نسل تا میر محمد خان',
                          Colors.white24),
                    if (clan != null)
                      _badge('شاخه‌ی ${clan.name}', Colors.white24),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (p.bio.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(p.bio,
                    style: const TextStyle(height: 1.8, fontSize: 12.5)),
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
                      'این اطلاعات محرمانه است؛ فقط برای مدیر برنامه',
                      style: TextStyle(fontSize: 10.5, color: Brand.textMuted),
                    ),
                  ] else
                    const Text(
                      'اطلاعات تماس فقط برای مدیر برنامه نمایش داده می‌شود.',
                      style: TextStyle(fontSize: 11, color: Brand.textMuted),
                    ),
                ],
              ),
            ),
          ),
          if (line != null && line.length > 1)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.account_tree_rounded,
                            size: 18, color: Brand.navy),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text('🌳 شجره‌ی نیاکان تا میر محمد خان',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: momLinks == 0
                                ? const Color(0xFFEAF4F2)
                                : const Color(0xFFFFF6E5),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            momLinks == 0 ? 'خط پدری' : 'ترکیبی',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: momLinks == 0
                                    ? Brand.teal
                                    : Brand.coral),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      momLinks == 0
                          ? 'کل مسیر از خط پدری است'
                          : 'شامل $momLinks پیوند از خط مادری',
                      style: const TextStyle(
                          fontSize: 10.5, color: Brand.textMuted),
                    ),
                    const SizedBox(height: 12),
                    _LineageTree(path: line),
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
                            size: 15, color: Brand.coral),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'اتصال مادری به میر محمد خان (فقط برای اطلاع):',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      maternal
                          .map((id) => data.byId(id)?.displayName ?? id)
                          .join(' ← '),
                      style:
                          const TextStyle(fontSize: 10.5, color: Colors.black54),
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
                  const Padding(
                    padding: EdgeInsets.all(4),
                    child: Row(
                      children: [
                        Icon(Icons.family_restroom_rounded,
                            size: 18, color: Brand.teal),
                        SizedBox(width: 8),
                        Text('اعضای خانواده',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  _FamilyGroup(p: p),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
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
      child:
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 11)),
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
}

class _LineageTree extends StatelessWidget {
  final List<String> path;
  const _LineageTree({required this.path});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    return Column(
      children: [
        for (var i = 0; i < path.length; i++)
          _LineageRow(
            index: i,
            total: path.length,
            person: data.byId(path[i]),
            id: path[i],
          ),
      ],
    );
  }
}

class _LineageRow extends StatelessWidget {
  final int index;
  final int total;
  final Person? person;
  final String id;
  const _LineageRow(
      {required this.index, required this.total, this.person, required this.id});

  @override
  Widget build(BuildContext context) {
    final name = person?.displayName ?? id;
    final isMe = index == 0;
    final isRoot = index == total - 1;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isMe
                    ? Brand.coral
                    : isRoot
                        ? Brand.navy
                        : Brand.teal.withOpacity(0.85),
              ),
              child: Center(
                child: isRoot
                    ? const Text('🌳',
                        style: TextStyle(fontSize: 13, color: Colors.white))
                    : Text(
                        isMe ? 'من' : '$index',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: isMe ? 10 : 12,
                            fontWeight: FontWeight.bold),
                      ),
              ),
            ),
            if (!isRoot)
              Container(width: 2, height: 18, color: const Color(0xFFCBD5E0)),
          ],
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => PersonScreen(personId: id)),
            ),
            child: Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: isMe
                    ? const Color(0xFFFFF6E5)
                    : isRoot
                        ? const Color(0xFFE8EEF8)
                        : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE0DAD2)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight:
                            isMe || isRoot ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ),
                  if (isMe)
                    const Text('شما',
                        style: TextStyle(fontSize: 10, color: Brand.coral))
                  else
                    const Icon(Icons.chevron_left_rounded,
                        size: 16, color: Brand.textMuted),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FamilyGroup extends StatelessWidget {
  final Person p;
  const _FamilyGroup({required this.p});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final rows = <Widget>[];

    void add(String emoji, Color color, String role, Person rel) {
      rows.add(
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withOpacity(0.13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(child: Text(emoji, style: const TextStyle(fontSize: 19))),
          ),
          title: Text(rel.displayName,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
          subtitle: Text(role, style: const TextStyle(fontSize: 10.5)),
          trailing: const Icon(Icons.chevron_left_rounded,
              size: 18, color: Brand.textMuted),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => PersonScreen(personId: rel.id)),
          ),
        ),
      );
    }

    final f = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
    final m = p.motherId.isNotEmpty ? data.byId(p.motherId) : null;
    final sp = p.partnerId.isNotEmpty ? data.byId(p.partnerId) : null;
    if (f != null) add('👨', const Color(0xFF457B9D), 'پدر', f);
    if (m != null) add('👩', const Color(0xFFE76F51), 'مادر', m);
    if (sp != null) add('💍', const Color(0xFF6D597A), 'همسر', sp);
    for (final k in data.childrenIds(p.id)) {
      final x = data.byId(k);
      if (x != null) {
        add('👶', const Color(0xFF2A9D8F),
            x.gender == 'Female' ? 'فرزند (دختر)' : 'فرزند (پسر)', x);
      }
    }
    for (final s in data.siblingsIds(p.id)) {
      final x = data.byId(s);
      if (x != null) {
        add(x.gender == 'Female' ? '👧' : '👦',
            const Color(0xFFB07D62),
            x.gender == 'Female' ? 'خواهر' : 'برادر', x);
      }
    }
    if (rows.isEmpty) {
      return const Text('عضوی ثبت نشده است',
          style: TextStyle(color: Brand.textMuted));
    }
    return Column(children: rows);
  }
}

class _ActionBar extends StatelessWidget {
  final Person person;
  const _ActionBar({required this.person});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10)],
        ),
          child: Row(
            children: [
              _action(context, '🎁', 'دعوت', Brand.coral,
                  () => showInviteSheet(context, person)),
              _sep(),
              _action(context, '⚠️', 'گزارش', const Color(0xFFB07D62), () {
                final note = TextEditingController();
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text('گزارش مشکل: ${person.displayName}'),
                    content: TextField(
                      controller: note,
                      maxLines: 4,
                      decoration: const InputDecoration(
                          hintText: 'مشکل یا اصلاح صحیح را بنویسید…'),
                    ),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('انصراف')),
                      ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          final ok = await reportPersonProblem(
                              person, note.text.trim());
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(ok
                                  ? 'گزارش برای مدیر ارسال شد ✓'
                                  : 'ارسال ممکن نشد')));
                        },
                        child: const Text('ارسال گزارش'),
                      ),
                    ],
                  ),
                );
              }),
              _sep(),
              _action(context, '🪪', 'شناسنامه', Brand.plum, () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => CardScreen(personId: person.id)),
                );
              }),
              _sep(),
              _action(context, '🔗', 'نسبت', Brand.teal, () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => RelationScreen(initialA: person.id)),
                );
              }),
            ],
          ),
      ),
    );
  }

  Widget _sep() => Container(
      width: 1, height: 30, color: const Color(0xFFE8E2D9));

  Widget _action(BuildContext context, String emoji, String label, Color color,
      VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 19)),
            const SizedBox(height: 2),
            Text(label,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: color)),
          ],
        ),
      ),
    );
  }
}
