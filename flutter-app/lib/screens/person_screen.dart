import 'package:flutter/material.dart';
import '../view_scope.dart';
import '../data.dart';
import '../engine.dart';
import '../invite_sheet.dart';
import '../privacy.dart';
import '../profile_photo.dart';
import '../profile_photos.dart';
import '../relation_paths.dart';
import '../session.dart';
import '../theme.dart';
import 'admin_panel_screen.dart' show reportPersonProblem;
import 'card_screen.dart';
import 'relation_screen.dart';
import 'chat_screen.dart';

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
    if (!canViewFull(p, Session.myId, Session.isAdmin)) {
      return Scaffold(
        bottomNavigationBar: _ActionBar(person: p),
        body: Column(
          children: [
            _LimitedHeader(p: p),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  _IdentityCard(p: p),
                  _RelationCard(target: p),
                  _LineageCard(p: p),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final clan = p.subClanId != null ? data.clanById(p.subClanId!) : null;
    final purePaternal = lineageToRootPaternal(p);
    final line = purePaternal ?? bestLineage(p);
    final maternal = lineageToRootMaternal(p);
    final momLinks = line != null ? maternalLinksIn(line) : 0;

    return Scaffold(
      bottomNavigationBar: _ActionBar(person: p),
      body: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: Brand.gradient,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
            ),
            padding: EdgeInsets.fromLTRB(
                12, MediaQuery.of(context).padding.top + 2, 12, 11),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.arrow_forward_rounded,
                          color: Colors.white, size: 21),
                      onPressed: () => backView(context),
                    ),
                  ],
                ),
                p.id == Session.myId
                    ? MyAvatar(
                        radius: 23,
                        letter: p.displayName.characters.first,
                        letterSize: 18)
                    : UserAvatar(
                        pid: p.id,
                        name: p.displayName,
                        radius: 23,
                      ),
                const SizedBox(height: 5),
                Text(
                  p.displayName,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 3),
                Text(
                  data.describe(p),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 10.5),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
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
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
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
          if (p.id != Session.myId) _RelationCard(target: p),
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
          if (maternal != null &&
              maternal.length > 1 &&
              '$maternal' != '$line')
            Card(
              color: const Color(0xFFFFF6E5),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.family_restroom_rounded,
                            size: 18, color: Brand.coral),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text('🌳 شجره‌ی مادری تا میر محمد خان',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        Text('خط مادری',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Brand.coral)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text('مسیر از طرف مادر تا میر محمد خان',
                        style:
                            TextStyle(fontSize: 10.5, color: Brand.textMuted)),
                    const SizedBox(height: 12),
                    _LineageTree(path: maternal),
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
          ),
        ],
      ),
    );
  }

  Widget _badge(String text, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child:
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 10)),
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
    final name = person == null
        ? id
        : displayNameFor(person!, myId: Session.myId, isAdmin: Session.isAdmin);
    final isMe = id == Session.myId;
    final isCurrent = index == 0;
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
                    : isCurrent
                        ? Brand.teal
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
            onTap: () => openView(context, PersonScreen(personId: id)),
            child: Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: isMe
                    ? const Color(0xFFFFF6E5)
                    : isCurrent
                        ? const Color(0xFFEAF4F2)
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
                        fontWeight: isMe || isCurrent || isRoot
                            ? FontWeight.bold
                            : FontWeight.normal,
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


class _FamilyProse extends StatelessWidget {
  final Person p;
  const _FamilyProse({required this.p});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final buf = StringBuffer();
    final name = displayNameFor(p, myId: Session.myId, isAdmin: Session.isAdmin);
    final father = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
    buf.write(name);
    if (father != null && father.name.isNotEmpty) {
      buf.write(p.gender == 'Female'
          ? ' دختر ${father.name} است'
          : ' پسر ${father.name} است');
    } else {
      buf.write(' است');
    }

    final kids = data.childrenIds(p.id).map((e) => data.byId(e)).whereType<Person>().toList();
    // همسران: از partnerId یا والدِ مقابل فرزندان
    final spouseMap = <String, Person?>{};
    if (p.partnerId.isNotEmpty) {
      spouseMap[p.partnerId] = data.byId(p.partnerId);
    }
    for (final k in kids) {
      final oid = p.gender == 'Male' ? k.motherId : k.fatherId;
      if (oid.isNotEmpty && !spouseMap.containsKey(oid)) {
        spouseMap[oid] = data.byId(oid);
      }
    }
    final spouses = spouseMap.entries.toList();

    String kidsProse(List<Person> ks) {
      final boys =
          ks.where((x) => x.gender != 'Female').map((x) => x.displayName).toList();
      final girls =
          ks.where((x) => x.gender == 'Female').map((x) => x.displayName).toList();
      final parts = <String>[];
      if (boys.isNotEmpty) {
        parts.add('${boys.length} پسر به نام‌های ${boys.join('، ')}');
      }
      if (girls.isNotEmpty) {
        parts.add('${girls.length} دختر به نام‌های ${girls.join('، ')}');
      }
      return parts.join(' و ');
    }

    if (spouses.length > 1) {
      buf.write(' و دارای ${spouses.length} همسر به نام‌های ');
      buf.write(spouses
          .map((e) => e.value == null
              ? 'نامشخص'
              : '${e.value!.displayName} (${e.value!.gender == 'Female' ? 'دختر' : 'پسر'} ${e.value!.fatherId.isNotEmpty ? (data.byId(e.value!.fatherId)?.name ?? 'نامشخص') : 'نامشخص'})')
          .join(' و '));
      buf.write(' است');
      for (var i = 0; i < spouses.length; i++) {
        final ks = kids
            .where((k) =>
                (p.gender == 'Male' ? k.motherId : k.fatherId) == spouses[i].key)
            .toList();
        if (ks.isEmpty) continue;
        buf.write('؛ از همسر ${i == 0 ? 'اول' : i == 1 ? 'دوم' : '${i + 1}'} ');
        buf.write(
            '${spouses[i].value?.displayName ?? 'نامشخص'} ${kidsProse(ks)} دارد');
      }
      buf.write('.');
    } else {
      final sp = spouses.isNotEmpty ? spouses.first.value : null;
      if (sp != null) {
        buf.write(' و همسرش ${sp.displayName} است');
      }
      if (kids.isNotEmpty) {
        buf.write('؛ ${kidsProse(kids)} دارد');
      }
      buf.write('.');
    }

    final sibs = data
        .siblingsIds(p.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .toList();
    final bros = sibs.where((s) => s.gender != 'Female').toList();
    final sis = sibs.where((s) => s.gender == 'Female').toList();
    if (bros.isNotEmpty) {
      buf.write(
          ' ${bros.length} برادر به نام‌های ${bros.map((x) => x.displayName).join('، ')} دارد');
    }
    if (sis.isNotEmpty) {
      buf.write(
          '؛ ${sis.length} خواهر به نام‌های ${sis.map((x) => x.displayName).join('، ')} دارد');
    }
    buf.write('.');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: const Color(0xFFEFF7F3),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFD9EBE3))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.menu_book_rounded, size: 16, color: Brand.teal),
              SizedBox(width: 6),
              Text('شرح خانواده',
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: Brand.navy)),
            ],
          ),
          const SizedBox(height: 8),
          Text(buf.toString(),
              style: const TextStyle(fontSize: 12.5, height: 2)),
        ],
      ),
    );
  }
}

class _FamilyGroup extends StatefulWidget {
  final Person p;
  const _FamilyGroup({required this.p});

  @override
  State<_FamilyGroup> createState() => _FamilyGroupState();
}

class _FamilyGroupState extends State<_FamilyGroup> {
  final Set<String> _open = {};

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final data = AppData.instance;

    Widget row(Person rel, String role, {String? badge, bool boldName = false}) {
      return ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: UserAvatar(pid: rel.id, name: rel.displayName, radius: 18),
        title: Row(
          children: [
            Expanded(
              child: Text(
                  displayNameFor(rel,
                      myId: Session.myId, isAdmin: Session.isAdmin),
                  style: TextStyle(
                      fontWeight: boldName ? FontWeight.w900 : FontWeight.bold,
                      fontSize: boldName ? 13.5 : 12.5)),
            ),
            if (badge != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                    color: const Color(0xFFFFF3D6),
                    borderRadius: BorderRadius.circular(8)),
                child: Text('🌳 $badge',
                    style: const TextStyle(
                        fontSize: 8.5, color: Color(0xFF8A6D1F))),
              ),
          ],
        ),
        subtitle: Text(role, style: const TextStyle(fontSize: 10)),
        trailing: const Icon(Icons.chevron_left_rounded,
            size: 18, color: Brand.textMuted),
        onTap: () => openView(context, PersonScreen(personId: rel.id)),
      );
    }

    Widget box(String title, IconData icon, List<Widget> rows,
        {Color tint = const Color(0xFFFCFBF8),
        Widget? trailing,
        bool collapsible = false,
        String key = ''}) {
      if (rows.isEmpty && trailing == null) return const SizedBox.shrink();
      final isOpen = !collapsible || _open.contains(key);
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        decoration: BoxDecoration(
            color: tint,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFEDE7DC))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: collapsible
                  ? () => setState(() {
                        _open.contains(key)
                            ? _open.remove(key)
                            : _open.add(key);
                      })
                  : null,
              child: Row(
                children: [
                  Icon(icon, size: 16, color: Brand.teal),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: Brand.navy)),
                  ),
                  if (trailing != null) trailing,
                  if (collapsible)
                    Icon(
                        isOpen
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: Brand.textMuted),
                ],
              ),
            ),
            const Divider(height: 8),
            if (isOpen) ...rows,
          ],
        ),
      );
    }

    String? clanBadge(Person? x) =>
        x != null && x.rootDistance != null ? 'از نسل میر محمد خان' : null;

    // والدین
    final f = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
    final m = p.motherId.isNotEmpty ? data.byId(p.motherId) : null;
    final parentRows = <Widget>[
      if (f != null) row(f, 'پدر', badge: clanBadge(f)),
      if (m != null) row(m, 'مادر', badge: clanBadge(m)),
    ];

    // فرزندان
    final kids = data
        .childrenIds(p.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .toList();

    // همسران: partnerId + والدِ مقابلِ فرزندان
    final spouseMap = <String, Person?>{};
    if (p.partnerId.isNotEmpty) {
      spouseMap[p.partnerId] = data.byId(p.partnerId);
    }
    for (final k in kids) {
      final oid = p.gender == 'Male' ? k.motherId : k.fatherId;
      if (oid.isNotEmpty && !spouseMap.containsKey(oid)) {
        spouseMap[oid] = data.byId(oid);
      }
    }
    final spouses = spouseMap.entries.toList();

    final boxes = <Widget>[
      box('پدر و مادر', Icons.favorite_rounded, parentRows,
          tint: const Color(0xFFF6FBF8)),
    ];

    if (spouses.length > 1) {
      // چندهمسری: هر همسر + فرزندانش در یک کادر
      for (var i = 0; i < spouses.length; i++) {
        final sp = spouses[i].value;
        final ks = kids
            .where((k) =>
                (p.gender == 'Male' ? k.motherId : k.fatherId) == spouses[i].key)
            .toList();
        final rows = <Widget>[
          if (sp != null)
            row(sp, 'همسر ${i + 1}', badge: clanBadge(sp), boldName: true),
          ...ks.map((k) => row(
              k, k.gender == 'Female' ? 'فرزند (دختر)' : 'فرزند (پسر)')),
        ];
        boxes.add(box(
            sp != null
                ? 'همسر: ${displayNameFor(sp, myId: Session.myId, isAdmin: Session.isAdmin)}'
                : 'همسر ${i + 1}',
            Icons.favorite_rounded,
            rows,
            tint: i.isEven
                ? const Color(0xFFFDFAF4)
                : const Color(0xFFF7F5FD)));
      }
      final rest = kids
          .where((k) =>
              (p.gender == 'Male' ? k.motherId : k.fatherId).isEmpty ||
              !spouseMap.containsKey(
                  p.gender == 'Male' ? k.motherId : k.fatherId))
          .toList();
      boxes.add(box(
          'سایر فرزندان',
          Icons.child_care_rounded,
          rest
              .map((k) => row(k,
                  k.gender == 'Female' ? 'فرزند (دختر)' : 'فرزند (پسر)'))
              .toList(),
          tint: const Color(0xFFFAFAF7)));
    } else {
      final sp = spouses.isNotEmpty ? spouses.first.value : null;
      if (sp != null) {
        boxes.add(box(
            'همسر',
            Icons.favorite_rounded,
            [row(sp, 'همسر', badge: clanBadge(sp))],
            tint: const Color(0xFFFDFAF4)));
      }
      final boys = kids
          .where((k) => k.gender != 'Female')
          .map((k) => row(k, 'فرزند (پسر)'))
          .toList();
      final girls = kids
          .where((k) => k.gender == 'Female')
          .map((k) => row(k, 'فرزند (دختر)'))
          .toList();
      boxes.add(box('پسران', Icons.boy_rounded, boys,
          tint: const Color(0xFFF7FBFD)));
      boxes.add(box('دختران', Icons.girl_rounded, girls,
          tint: const Color(0xFFFDF7FB)));
    }

    // برادران و خواهران (کشویی برای افراد دارای همسر/فرزند)
    final sibs = data
        .siblingsIds(p.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .toList();
    final bros = sibs.where((s) => s.gender != 'Female').toList();
    final sis = sibs.where((s) => s.gender == 'Female').toList();
    final hasOwnFamily = spouses.isNotEmpty || kids.isNotEmpty;

    boxes.add(box(
      'برادران',
      Icons.male_rounded,
      bros.map((s) => row(s, 'برادر')).toList(),
      tint: const Color(0xFFF6FAF7),
      collapsible: hasOwnFamily,
      key: 'bros',
      trailing: hasOwnFamily
          ? Text('${bros.length} برادر',
              style: const TextStyle(fontSize: 10, color: Brand.textMuted))
          : null,
    ));
    boxes.add(box(
      'خواهران',
      Icons.female_rounded,
      sis.map((s) => row(s, 'خواهر')).toList(),
      tint: const Color(0xFFFAF6FA),
      collapsible: hasOwnFamily,
      key: 'sis',
      trailing: hasOwnFamily
          ? Text('${sis.length} خواهر',
              style: const TextStyle(fontSize: 10, color: Brand.textMuted))
          : null,
    ));

    return Column(children: boxes);
  }
}

class _ActionBar extends StatelessWidget {
  final Person person;
  const _ActionBar({required this.person});

  @override
  Widget build(BuildContext context) {
    final full = canViewFull(person, Session.myId, Session.isAdmin);
    final hiddenFemale = person.gender == 'Female' && !full;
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
              if (!hiddenFemale) ...[
                _action(context, '🎁', 'دعوت', Brand.coral,
                    () => showInviteSheet(context, person)),
                _sep(),
              ],
              _action(context, '⚠️', 'گزارش', const Color(0xFFB07D62), () {
                final note = TextEditingController();
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(
                        'گزارش مشکل: ${displayNameFor(person, myId: Session.myId, isAdmin: Session.isAdmin)}'),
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
              if (full) ...[
                _action(context, '🪪', 'شناسنامه', Brand.plum, () {
                  openView(context, CardScreen(personId: person.id));
                }),
                _sep(),
              ],
              _action(context, '💬', 'پیام', Brand.teal, () {
                openView(context, ChatScreen(dmPerson: person.id));
              }),
              _sep(),
              _action(context, '🔗', 'نسبت', Brand.teal, () {
                openView(context, RelationScreen(initialA: person.id));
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


class _LimitedHeader extends StatelessWidget {
  final Person p;
  const _LimitedHeader({required this.p});

  @override
  Widget build(BuildContext context) {
    final isFemale = p.gender == 'Female';
    return Container(
      decoration: const BoxDecoration(
        gradient: Brand.gradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
      ),
      padding: EdgeInsets.fromLTRB(
          12, MediaQuery.of(context).padding.top + 2, 12, 11),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.arrow_forward_rounded,
                    color: Colors.white, size: 21),
                onPressed: () => backView(context),
              ),
            ],
          ),
          CircleAvatar(
            radius: 23,
            backgroundColor: Colors.white.withOpacity(0.2),
            child: Text(
              isFemale ? '👩' : (p.displayName.characters.first),
              style: TextStyle(
                  color: Colors.white,
                  fontSize: isFemale ? 17 : 18,
                  fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            isFemale ? 'بانوی خانواده' : p.displayName,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 3),
          Text(
            isFemale
                ? 'به حریم خصوصی بانوان، نام و جزئیات فقط برای بستگان درجه ۱ تا ۴ نمایش داده می‌شود'
                : 'اطلاعات شناسایی محدود — جزئیات کامل فقط برای بستگان درجه ۱ تا ۴',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 10.5),
          ),
        ],
      ),
    );
  }
}

class _IdentityCard extends StatelessWidget {
  final Person p;
  const _IdentityCard({required this.p});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final father = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
    final isFemale = p.gender == 'Female';
    final rows = <Widget>[];
    if (!isFemale) {
      if (father != null && father.name.isNotEmpty) {
        rows.add(_row('نام پدر', father.name));
      }
      final brothers = data
          .siblingsIds(p.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((s) => s.gender == 'Male' && s.name.isNotEmpty)
          .map((s) => shortName(s.name))
          .toList();
      if (brothers.isNotEmpty) {
        rows.add(_row('نام برادران', brothers.join('، ')));
      }
    }
    if (p.surnameAtBirth.isNotEmpty) {
      rows.add(_row('اهل', p.surnameAtBirth));
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.badge_rounded, size: 18, color: Brand.navy),
                SizedBox(width: 8),
                Text('اطلاعات شناسایی',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              const Text('اطلاعاتی ثبت نشده است',
                  style: TextStyle(color: Brand.textMuted))
            else
              ...rows,
          ],
        ),
      ),
    );
  }

  Widget _row(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 90,
              child: Text(k,
                  style:
                      const TextStyle(color: Brand.textMuted, fontSize: 12))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}

class _RelationCard extends StatelessWidget {
  final Person target;
  const _RelationCard({required this.target});

  @override
  Widget build(BuildContext context) {
    final myId = Session.myId;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.link_rounded, size: 18, color: Brand.teal),
                SizedBox(width: 8),
                Text('نقطه‌ی اشتراک شما',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 10),
            if (myId.isEmpty)
              const Text('برای مشاهده‌ی نسبت، وارد حساب خود شوید.',
                  style: TextStyle(color: Brand.textMuted, fontSize: 12))
            else
              RelationPathsCard(aId: myId, bId: target.id),
          ],
        ),
      ),
    );
  }
}

class _LineageCard extends StatelessWidget {
  final Person p;
  const _LineageCard({required this.p});

  @override
  Widget build(BuildContext context) {
    final line = lineageToRootPaternal(p) ?? bestLineage(p);
    if (line == null || line.length < 2) return const SizedBox.shrink();
    final data = AppData.instance;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.account_tree_rounded, size: 18, color: Brand.navy),
                SizedBox(width: 8),
                Text('نردبان شجره تا میر محمد خان',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 4,
              runSpacing: 6,
              children: [
                for (var i = 0; i < line.length; i++) ...[
                  if (i > 0)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 2),
                      child:
                          Text('←', style: TextStyle(color: Brand.coral)),
                    ),
                  Text(
                      line[i] == p.id
                          ? displayNameFor(p,
                              myId: Session.myId, isAdmin: Session.isAdmin)
                          : displayNameFor(
                              data.byId(line[i]) ?? p,
                              myId: Session.myId, isAdmin: Session.isAdmin),
                      style: const TextStyle(fontSize: 11.5)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
