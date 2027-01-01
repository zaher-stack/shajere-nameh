import 'package:flutter/material.dart';
import '../i18n.dart';
import '../view_scope.dart';
import '../contacts.dart';
import '../chat_transport.dart';
import '../data.dart';
import '../engine.dart';
import '../funds.dart';
import '../invite_sheet.dart';
import '../kinship.dart';
import '../presence_service.dart';
import '../privacy.dart';
import '../profile_photo.dart';
import '../profile_photos.dart';
import '../photo_viewer.dart';
import '../relation_paths.dart';
import '../session.dart';
import '../theme.dart';
import '../person_report.dart' show reportPersonProblem;
import 'card_screen.dart';
import 'relation_screen.dart';
import 'chat_screen.dart';

/// باز کردن عکس پروفایل به‌صورت تمام‌صفحه با بزرگ‌نمایی
Future<void> _openProfilePhoto(BuildContext context, Person p) async {
  final memBytes = ProfilePhotos.memBytesFor(p.id);
  String? path;
  if (Session.myId.isNotEmpty && p.id == Session.myId) {
    path = await ProfilePhoto.path();
  }
  path ??= ProfilePhotos.urlFor(p.id);
  path ??= await ProfilePhotos.pathFor(p.id);
  if ((path == null || path.isEmpty) && (memBytes == null || memBytes.isEmpty)) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr('تصویر پروفایل برای این شخص ثبت نشده است.'))),
      );
    }
    return;
  }
  if (!context.mounted) return;
  final photoPath = path ?? '';
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => PhotoViewerScreen(
        path: photoPath,
        bytes: memBytes,
        title: p.displayName,
      ),
    ),
  );
}

class PersonScreen extends StatefulWidget {
  final String personId;
  const PersonScreen({super.key, required this.personId});

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  // محاسبه‌های پرهزینه‌ی شجره‌شناسی (زنجیرهٔ والدين، خطیر مادري)
  // فقط یک بار در initState انجام می‌شود تا هر بار که build اجرا می‌شود
  // دوباره کل شجره را پیمایش نکند — این دلیل اصلی لج بخورده‌ی پروفایل بود.
  List<String>? _line;
  List<String>? _maternal;
  int _momLinks = 0;
  int? _clanId;

  @override
  void didUpdateWidget(PersonScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.personId != widget.personId) {
      _line = null;
      _maternal = null;
      _momLinks = 0;
      _clanId = null;
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    _compute();
  }

  void _compute() {
    final data = AppData.instance;
    final p = data.byId(widget.personId);
    if (p == null) return;
    _clanId = p.subClanId;
    final purePaternal = lineageToRootPaternal(p);
    _line = purePaternal ?? bestLineage(p);
    _maternal = lineageToRootMaternal(p);
    _momLinks = _line != null ? maternalLinksIn(_line!) : 0;
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final p = data.byId(widget.personId);
    if (p == null) {
      return Scaffold(
        appBar: AppBar(title:       Text(tr('شخص'))),
        body:       Center(child: Text(tr('یافت نشد'))),
      );
    }
    if (!canViewFull(p, Session.myId, Session.isAdmin)) {
      if (isProtectedWoman(p)) {
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_forward_rounded),
              onPressed: () => backView(context),
            ),
            title:       Text(tr('حریم خصوصی')),
          ),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Brand.navy.withOpacity(0.08),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.lock_rounded,
                        size: 46, color: Brand.navy),
                  ),
                  const SizedBox(height: 16),
                        Text(
                    tr('دسترسی به این پروفایل محدود است'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Brand.navy),
                  ),
                  const SizedBox(height: 10),
                        Text(
                    tr('برای حفظ حریم خصوصی بانوان نسل‌های جدید، مشاهدهٔ پروفایل و جزئیات فقط برای بستگان نزدیک تا درجهٔ مجاز (تعیین‌شده توسط مدیر) امکان‌پذیر است.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12.5, height: 1.8, color: Brand.textMuted),
                  ),
                  const SizedBox(height: 20),
                  OutlinedButton.icon(
                    onPressed: () => backView(context),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label:       Text(tr('بازگشت')),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return Scaffold(
        bottomNavigationBar: _ActionBar(person: p),
        body: CustomScrollView(
          slivers: [
            _CollapsingHeader(
              topPad: MediaQuery.of(context).padding.top,
              expanded: _LimitedHeader(p: p),
              compact: Padding(
                padding: EdgeInsets.fromLTRB(
                    12, MediaQuery.of(context).padding.top + 2, 4, 8),
                child: Row(
                  children: [
                    IconButton(
                      constraints: const BoxConstraints(
                          minWidth: 44, minHeight: 44),
                      icon: const Icon(Icons.arrow_forward_rounded,
                          color: Colors.white, size: 23),
                      onPressed: () => backView(context),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Text(
                        p.gender == 'Female'
                            ? tr('بانوی خانواده')
                            : p.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverList(
              delegate: SliverChildListDelegate([
                _IdentityCard(p: p),
                _RelationCard(target: p),
                _LineageCard(p: p),
                const SizedBox(height: 24),
              ]),
            ),
          ],
        ),
      );
    }
    // clan و زنجیرهٔ والدين از state缓存 شده‌اند — فقط یک بار محاسبه شد.
    final clan = _clanId != null ? data.clanById(_clanId!) : null;
    final line = _line;
    final maternal = _maternal;
    final momLinks = _momLinks;

    return Scaffold(
      bottomNavigationBar: _ActionBar(person: p),
      body: RepaintBoundary(
        key: ValueKey(widget.personId),
        child: CustomScrollView(
          slivers: [
            _CollapsingHeader(
              topPad: MediaQuery.of(context).padding.top,
              expanded: Container(
                padding: EdgeInsets.fromLTRB(
                    12, MediaQuery.of(context).padding.top + 2, 12, 11),
                child: Column(
                  children: [
                Row(
                  children: [
                    IconButton(
                      constraints:
                          const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: const Icon(Icons.arrow_forward_rounded,
                          color: Colors.white, size: 23),
                      onPressed: () => backView(context),
                    ),
                  ],
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openProfilePhoto(context, p),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: p.id == Session.myId
                        ? MyAvatar(
                            radius: 40,
                            letter: p.displayName.characters.first,
                            letterSize: 30)
                        : UserAvatar(
                            pid: p.id,
                            name: p.displayName,
                            radius: 40,
                          ),
                  ),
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
                    if (p.deceased) _badge(tr('مرحوم'), Colors.white24),
                    if (p.gender.isNotEmpty)
                      _badge(p.gender == 'Male' ? tr('مرد') : tr('زن'), Colors.white24),
                    if (p.rootDistance != null)
                      _badge(trf('{0} نسل تا میر محمد خان', [p.rootDistance]),
                          Colors.white24),
                    if (clan != null)
                      _badge(trf('شاخه‌ی {0}', [clan.name]), Colors.white24),
                  ],
                ),
                  ],
                ),
              ),
              compact: Padding(
                padding: EdgeInsets.fromLTRB(
                    12, MediaQuery.of(context).padding.top + 2, 4, 8),
                child: Row(
                  children: [
                    IconButton(
                      constraints:
                          const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: const Icon(Icons.arrow_forward_rounded,
                          color: Colors.white, size: 23),
                      onPressed: () => backView(context),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Text(
                        p.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverList(
              delegate: SliverChildListDelegate([
          const SizedBox(height: 8),
          if (p.bio.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(soraniIfCkb(p.bio),
                    style: const TextStyle(height: 1.8, fontSize: 12.5)),
              ),
            ),
          if (canViewContact(p, Session.myId, Session.isAdmin))
            _ContactCard(p: p),
          _PresenceStatsCard(personId: p.id),
          _FamilyProseCard(p: p),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                        Padding(
                    padding: EdgeInsets.all(4),
                    child: Row(
                      children: [
                        Icon(Icons.family_restroom_rounded,
                            size: 18, color: Brand.teal),
                        SizedBox(width: 8),
                        Text(tr('اعضای خانواده'),
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  _FamilyGroup(p: p),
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
                              Expanded(
                          child: Text(tr('شجره‌ی نیاکان تا میر محمد خان'),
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
                            momLinks == 0 ? tr('خط پدری') : tr('ترکیبی'),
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
                          ? tr('کل مسیر از خط پدری است')
                          : trf('شامل {0} پیوند از خط مادری', [momLinks]),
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
                          Row(
                      children: [
                        Icon(Icons.family_restroom_rounded,
                            size: 18, color: Brand.coral),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(tr('شجره‌ی مادری تا میر محمد خان'),
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        Text(tr('خط مادری'),
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Brand.coral)),
                      ],
                    ),
                    const SizedBox(height: 4),
                          Text(tr('مسیر از طرف مادر تا میر محمد خان'),
                        style:
                            TextStyle(fontSize: 10.5, color: Brand.textMuted)),
                    const SizedBox(height: 12),
                    _LineageTree(path: maternal),
                  ],
                ),
              ),
            ),
          _RelativesCard(p: p),
          const SizedBox(height: 24),
              ]),
            ),
          ],
        ),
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

}

/// هدر گرادیانی جمع‌شوندهٔ صفحهٔ پروفایل: در بالای صفحه کامل دیده می‌شود
/// (عکس، نام، توضیحات و نشان‌ها) و با اسکرول به پایین به‌تدریج فقط نوار
/// فشرده (دکمهٔ بازگشت + نام) باقی می‌ماند تا فضای بیشتری برای محتوا باشد؛
/// با برگشت اسکرول به بالا هدر کامل برمی‌گردد. ارتفاع حالت کامل در اولین
/// فریم اندازه‌گیری می‌شود تا با هر پروفایل (نام یک‌خطی/چندخطی) دقیق باشد.
class _CollapsingHeader extends StatefulWidget {
  final Widget expanded;
  final Widget compact;
  final double topPad;
  const _CollapsingHeader(
      {required this.expanded, required this.compact, required this.topPad});

  @override
  State<_CollapsingHeader> createState() => _CollapsingHeaderState();
}

class _CollapsingHeaderState extends State<_CollapsingHeader> {
  final _key = GlobalKey();
  double? _h;
  double? _lastW;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // با تغییر عرض صفحه (چرخش گوشی) شکست خطوط نام/توضیحات عوض می‌شود؛
    // ارتفاع هدر باید دوباره اندازه‌گیری شود (build بعدی خودکار اجرا می‌شود)
    final w = MediaQuery.of(context).size.width;
    if (_lastW != null && _lastW != w) _h = null;
    _lastW = w;
  }

  @override
  Widget build(BuildContext context) {
    if (_h == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final rb = _key.currentContext?.findRenderObject() as RenderBox?;
        if (rb != null && mounted && _h == null) {
          setState(() => _h = rb.size.height);
        }
      });
      return SliverToBoxAdapter(
        child: Container(
          key: _key,
          decoration: const BoxDecoration(
            gradient: Brand.gradient,
            borderRadius:
                BorderRadius.vertical(bottom: Radius.circular(22)),
          ),
          child: widget.expanded,
        ),
      );
    }
    return SliverPersistentHeader(
      pinned: true,
      delegate: _CollapsingHeaderDelegate(
        expanded: widget.expanded,
        compact: widget.compact,
        maxExtent: _h!,
        minExtent: widget.topPad + 54,
      ),
    );
  }
}

class _CollapsingHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget expanded;
  final Widget compact;
  final double maxE;
  final double minE;
  const _CollapsingHeaderDelegate({
    required this.expanded,
    required this.compact,
    required double maxExtent,
    required double minExtent,
  })  : maxE = maxExtent,
        minE = minExtent;

  @override
  double get maxExtent => maxE;

  @override
  double get minExtent => minE;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    final range = maxE - minE;
    final t = range <= 0 ? 0.0 : (shrinkOffset / range).clamp(0.0, 1.0);
    final h = maxE - shrinkOffset.clamp(0.0, range);
    // محتوای کامل در نیمهٔ اول اسکرول محو و نوار فشرده در ادامه ظاهر می‌شود
    final expO = (1 - t * 1.7).clamp(0.0, 1.0);
    final cmpO = ((t - 0.45) / 0.4).clamp(0.0, 1.0);
    return ClipRect(
      child: Container(
        height: h,
        decoration: BoxDecoration(
          gradient: Brand.gradient,
          borderRadius:
              BorderRadius.vertical(bottom: Radius.circular(22 * (1 - t))),
        ),
        child: Stack(
          children: [
            if (expO > 0)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: expO < 0.98,
                  child: Opacity(opacity: expO, child: expanded),
                ),
              ),
            if (cmpO > 0)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: cmpO < 0.98,
                  child: Opacity(opacity: cmpO, child: compact),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_CollapsingHeaderDelegate old) =>
      old.maxE != maxE || old.minE != minE;
}

/// کارت اطلاعات تماس: نمایش شماره/آدرس (با اعمال ثبت‌های خودِ کاربر)
/// و ویرایشِ فقط برای خودِ صاحب پروفایل.
class _ContactCard extends StatefulWidget {
  final Person p;
  const _ContactCard({required this.p});

  @override
  State<_ContactCard> createState() => _ContactCardState();
}

class _ContactCardState extends State<_ContactCard> {
  bool _saving = false;

  Future<void> _editMyContact() async {
    final p = widget.p;
    final mobCtrl =
        TextEditingController(text: ContactBook.mobOf(p.id, p.mobile));
    final addrCtrl =
        TextEditingController(text: ContactBook.addrOf(p.id, p.address));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title:       Text(tr('ویرایش اطلاعات تماس من')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: mobCtrl,
              keyboardType: TextInputType.phone,
              decoration:       InputDecoration(
                labelText: tr('شماره تلفن'),
                hintText: '09xxxxxxxxx',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: addrCtrl,
              decoration:       InputDecoration(labelText: tr('آدرس')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:       Text(tr('انصراف')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child:       Text(tr('ذخیره')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    final saved = await ContactBook.save(
      p.id,
      mobile: mobCtrl.text.trim(),
      address: addrCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(saved
          ? tr('ثبت شد — شماره‌تان روی پروفایل شما دیده می‌شود')
          : tr('ذخیره نشد؛ اینترنت را چک کنید و دوباره تلاش کنید')),
    ));
  }

  Widget _row(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(icon, size: 16, color: Brand.textMuted),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final mob = ContactBook.mobOf(p.id, p.mobile);
    final addr = ContactBook.addrOf(p.id, p.address);
    final isSelf = p.id == Session.myId;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.contact_phone_rounded,
                    size: 18, color: Brand.coral),
                const SizedBox(width: 8),
                      Text(tr('اطلاعات تماس'),
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                if (isSelf)
                  TextButton(
                    onPressed: _saving ? null : _editMyContact,
                    child: Text(_saving ? tr('در حال ذخیره…') : tr('ویرایش'),
                        style: const TextStyle(fontSize: 12)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (mob.isNotEmpty) _row(Icons.phone_rounded, mob),
            if (addr.isNotEmpty) _row(Icons.location_on_rounded, soraniIfCkb(addr)),
            if (mob.isEmpty && addr.isEmpty)
                    Text(tr('ثبت نشده'),
                  style: TextStyle(color: Brand.textMuted)),
            const SizedBox(height: 8),
                  Text(
              tr('این اطلاعات برای مدیر برنامه و بستگان درجه ۱ تا ۴ قابل مشاهده است؛ ') +
              tr('برای دیگران محرمانه می‌ماند.'),
              style: TextStyle(fontSize: 10.5, color: Brand.textMuted),
            ),
          ],
        ),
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
                        isMe ? tr('من') : '$index',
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
                          Text(tr('شما'),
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


/// متن کامل شرح خانواده بهصورت نوشتاری — برای خودتان و دیگران (در سطح
/// دسترسی کامل) با جزئیات: فرزند و نوهٔ چه کسی، نسل مادری، و نام خواهران
/// و برادران. برای تست‌ها عمومی است.
/// یک قطعه از متن خانوادگی؛ bold=true یعنی این بخش نامِ یک فرد است
/// و باید در نمایش، کمی پررنگ‌تر و برجسته‌تر نشان داده شود.
typedef ProsePart = ({String text, bool bold});

List<ProsePart> buildFamilyProseParts(Person p,
    {String? myId, bool isAdmin = false}) {
  String nameOf(Person x) => displayNameFor(x,
      myId: myId, isAdmin: isAdmin, comparison: true);
  bool canSee(Person x) => canSeePerson(x, myId, isAdmin);
  Person? byId(String id) => id.isEmpty ? null : AppData.instance.byId(id);
  String aside(Person? ancestor) {
    if (ancestor == null) return '';
    final f = byId(ancestor.fatherId);
    if (f == null) return '';
    final w = ancestor.gender == 'Female' ? tr('دختر') : tr('پسر');
    return ' ($w ${nameOf(f)})';
  }

  final data = AppData.instance;
  final out = <ProsePart>[];
  void add(String text, {bool bold = false}) =>
      out.add((text: text, bold: bold));
  void joinClauses(List<List<ProsePart>> clauses) {
    for (var i = 0; i < clauses.length; i++) {
      if (i > 0) add(tr(' و '));
      for (final seg in clauses[i]) add(seg.text, bold: seg.bold);
    }
  }

  List<ProsePart> clause(String prefix, String name, [String suffix = '']) =>
      [(text: prefix, bold: false), (text: name, bold: true), (text: suffix, bold: false)];

  final isMe = p.id == myId;
  final endVerb = isMe ? tr('هستید') : tr('است');

  final father = byId(p.fatherId);
  final mother = byId(p.motherId);
  final pgf = father == null ? null : byId(father.fatherId);
  final mgf = mother == null ? null : byId(mother.fatherId);
  final mgm = mother == null ? null : byId(mother.motherId);

  // همسران (دوطرفه + یک‌طرفه + والدِ مقابلِ فرزندان) — با رعایت کامل حریم بانوان زنده نسل جدید
  final rawSpouses = data.spousesOf(p.id);
  final visibleSpouses = rawSpouses.where(canSee).toList();
  final hasFallbackPartnerName =
      rawSpouses.isEmpty && p.partnerName.isNotEmpty && p.partnerId.isEmpty;
  final rawKids =
      data.childrenIds(p.id).map(byId).whereType<Person>().toList();
  final visibleKids = rawKids.where(canSee).toList();

  final first = <List<ProsePart>>[];
  if (father != null && canSee(father)) first.add(clause(tr('فرزند '), nameOf(father)));
  if (pgf != null && canSee(pgf)) {
    first.add(clause(tr('نوه '), nameOf(pgf), aside(pgf)));
  }
  if (mother != null && canSee(mother)) first.add(clause(tr('فرزند '), nameOf(mother)));
  if (first.isEmpty &&
      mgf == null &&
      mgm == null &&
      visibleSpouses.isEmpty &&
      !hasFallbackPartnerName &&
      visibleKids.isEmpty) {
    return const [];
  }

  if (isMe) {
    add(tr('شما '));
    add(nameOf(p), bold: true);
  } else {
    add(nameOf(p), bold: true);
  }

  if (first.isNotEmpty) {
    add(' ');
    joinClauses(first);
    add(' $endVerb.');
  } else {
    add(' $endVerb.');
  }

  final mat = <List<ProsePart>>[];
  if (mgf != null) mat.add(clause(tr('نوه '), nameOf(mgf), aside(mgf)));
  if (mgm != null) mat.add(clause(tr('نوه '), nameOf(mgm), aside(mgm)));
  if (mat.isNotEmpty) {
    add(tr(' و از طرف مادری '));
    joinClauses(mat);
    add(' $endVerb.');
  }

  // نام همسر(ان) — شامل پیوندهای یک‌طرفه، دوطرفه و والدِ مقابلِ فرزندان — با حفظ کامل حریم بانوان
  if (visibleSpouses.isNotEmpty) {
    if (visibleSpouses.length == 1) {
      final sp = visibleSpouses.first;
      final spName = nameOf(sp);
      add(isMe ? tr(' همسر شما ') : tr(' همسرش '));
      add(spName, bold: true);
      add(tr(' است.'));
      final tA = bloodKinshipTerm(sp, p);
      final tB = bloodKinshipTerm(p, sp);
      if (tA != null && tB != null) {
        add(' ');
        if (isMe) {
          add(tr('شما و '));
        } else {
          add(nameOf(p), bold: true);
          add(tr(' و '));
        }
        add(spName, bold: true);
        add(trf(' علاوه بر زن و شوهری، {0} و {1}ِ یکدیگر نیز هستند.', [tA, tB]));
      }
    } else {
      add(isMe ? tr(' همسران شما ') : tr(' همسرانش '));
      for (var i = 0; i < visibleSpouses.length; i++) {
        if (i == visibleSpouses.length - 1) {
          add(tr(' و '));
        } else if (i > 0) {
          add('، ');
        }
        add(nameOf(visibleSpouses[i]), bold: true);
      }
      add(tr(' هستند.'));
      for (final sp in visibleSpouses) {
        final tA = bloodKinshipTerm(sp, p);
        final tB = bloodKinshipTerm(p, sp);
        if (tA != null && tB != null) {
          add(' ');
          add(isMe ? tr('شما و ') : trf('{0} و ', [nameOf(p)]));
          add(nameOf(sp), bold: true);
          add(trf(' علاوه بر زن و شوهری، {0} و {1}ِ یکدیگر نیز هستند.', [tA, tB]));
        }
      }
    }
  } else if (hasFallbackPartnerName) {
    add(isMe ? tr(' همسر شما ') : tr(' همسرش '));
    add(soraniIfCkb(p.partnerName), bold: true);
    add(tr(' است.'));
  } else if (rawSpouses.isEmpty) {
    // تنها وقتی هیچ همسری در کل شجره‌نامه ثبت نشده (نه زمانی که به علت حریم پنهان است)
    add(isMe
        ? tr(' همسر شما در شجره‌نامه ثبت نشده است.')
        : tr(' همسرش در شجره‌نامه ثبت نشده است.'));
  }

  // کمکی: تبدیل لیست فرزندان یک گروه به عبارات «X پسر به نام‌های ... و Y دختر به نام‌های ...»
  List<List<ProsePart>> kidsClauses(List<Person> list) {
    final sons = list.where((k) => k.gender != 'Female').map(nameOf).toList();
    final daughters =
        list.where((k) => k.gender == 'Female').map(nameOf).toList();
    final kidParts = <List<ProsePart>>[];
    if (sons.isNotEmpty) {
      final segs = <ProsePart>[
        (
          text: sons.length == 1
              ? tr('۱ پسر به نام ')
              : trf('{0} پسر به نام‌های ', [sons.length]),
          bold: false,
        ),
      ];
      for (var i = 0; i < sons.length; i++) {
        if (i > 0) segs.add((text: '، ', bold: false));
        segs.add((text: sons[i], bold: true));
      }
      kidParts.add(segs);
    }
    if (daughters.isNotEmpty) {
      final segs = <ProsePart>[
        (
          text: daughters.length == 1
              ? tr('۱ دختر به نام ')
              : trf('{0} دختر به نام‌های ', [daughters.length]),
          bold: false,
        ),
      ];
      for (var i = 0; i < daughters.length; i++) {
        if (i > 0) segs.add((text: '، ', bold: false));
        segs.add((text: daughters[i], bold: true));
      }
      kidParts.add(segs);
    }
    return kidParts;
  }

  // فرزندان: در چندهمسری، ابتدا نام همهٔ همسران ذکر شده و سپس فرزندان هر همسر جداگانه نوشته می‌شوند
  if (visibleSpouses.length > 1 && visibleKids.isNotEmpty) {
    final matchedKidIds = <String>{};
    for (final sp in visibleSpouses) {
      final spKids = visibleKids.where((k) {
        final otherParent = p.gender == 'Female' ? k.fatherId : k.motherId;
        return otherParent == sp.id;
      }).toList();
      if (spKids.isEmpty) continue;
      for (final k in spKids) matchedKidIds.add(k.id);
      final clauses = kidsClauses(spKids);
      if (clauses.isEmpty) continue;
      add(tr(' از '));
      add(nameOf(sp), bold: true);
      add(': ');
      joinClauses(clauses);
      add(isMe ? tr(' دارید.') : tr(' دارد.'));
    }
    final unassigned =
        visibleKids.where((k) => !matchedKidIds.contains(k.id)).toList();
    if (unassigned.isNotEmpty) {
      final clauses = kidsClauses(unassigned);
      if (clauses.isNotEmpty) {
        add(tr(' سایر فرزندان: '));
        joinClauses(clauses);
        add(isMe ? tr(' دارید.') : tr(' دارد.'));
      }
    }
  } else if (visibleKids.isNotEmpty) {
    final clauses = kidsClauses(visibleKids);
    if (clauses.isNotEmpty) {
      add(' ');
      if (isMe) {
        add(tr('شما '));
        joinClauses(clauses);
        add(tr(' دارید.'));
      } else {
        joinClauses(clauses);
        add(tr(' دارد.'));
      }
    }
  }

  // نسبت خونیِ پدر و مادرِ همین فرد (روی پروفایل فرزندان گفته می‌شود)
  if (father != null && mother != null &&
      (father.partnerId == mother.id || mother.partnerId == father.id)) {
    final tA = bloodKinshipTerm(mother, father);
    final tB = bloodKinshipTerm(father, mother);
    if (tA != null && tB != null) {
      add(' ');
      add(isMe ? tr('پدر و مادر شما') : tr('پدر و مادرش'));
      add(trf(' علاوه بر زن و شوهری، {0} و {1}ِ یکدیگر نیز هستند.', [tA, tB]));
    }
  }

  final sibs = data
      .siblingsIds(p.id)
      .map(byId)
      .whereType<Person>()
      .where(canSee)
      .toList();
  final bros = sibs.where((s) => s.gender != 'Female').map(nameOf).toList();
  final sis = sibs.where((s) => s.gender == 'Female').map(nameOf).toList();
  if (bros.isNotEmpty || sis.isNotEmpty) {
    final parts = <List<ProsePart>>[];
    if (bros.isNotEmpty) {
      final segs = <ProsePart>[
        (text: trf('{0} برادر به نام‌های ', [bros.length]), bold: false),
      ];
      for (var i = 0; i < bros.length; i++) {
        if (i > 0) segs.add((text: '، ', bold: false));
        segs.add((text: bros[i], bold: true));
      }
      parts.add(segs);
    }
    if (sis.isNotEmpty) {
      final segs = <ProsePart>[
        (text: trf('{0} خواهر به نام‌های ', [sis.length]), bold: false),
      ];
      for (var i = 0; i < sis.length; i++) {
        if (i > 0) segs.add((text: '، ', bold: false));
        segs.add((text: sis[i], bold: true));
      }
      parts.add(segs);
    }
    add(' ');
    if (isMe) {
      add(tr('شما '));
      joinClauses(parts);
      add(tr(' دارید.'));
    } else {
      joinClauses(parts);
      add(tr(' دارد.'));
    }
  }
  return out;
}

/// همان متن خانوادگی به‌صورت رشته (برای تست‌ها و جاهای ساده)
String buildFamilyProse(Person p, {String? myId, bool isAdmin = false}) =>
    buildFamilyProseParts(p, myId: myId, isAdmin: isAdmin)
        .map((e) => e.text)
        .join();

/// همان متن، اما نام‌ها پررنگ برای نمایش در کارت متن توضیحات
List<TextSpan> buildFamilyProseSpans(Person p,
        {String? myId, bool isAdmin = false}) =>
    buildFamilyProseParts(p, myId: myId, isAdmin: isAdmin)
        .map((e) => TextSpan(
            text: e.text,
            style: e.bold
                ? const TextStyle(fontWeight: FontWeight.w700)
                : null))
        .toList();

/// شرح کامل خانواده بهصورت نوشتاری (با رعایت سطح دسترسی)
/// + کشوهای عموها / عمه‌ها / دایی‌ها / خاله‌ها با فرزندان هرکدام
class _FamilyProseCard extends StatefulWidget {
  final Person p;
  const _FamilyProseCard({required this.p});

  @override
  State<_FamilyProseCard> createState() => _FamilyProseCardState();
}

class _FamilyProseCardState extends State<_FamilyProseCard> {
  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final proseSpans =
        buildFamilyProseSpans(p, myId: Session.myId, isAdmin: Session.isAdmin);
    if (proseSpans.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
                  Row(
              children: [
                Icon(Icons.menu_book_rounded, size: 16, color: Brand.teal),
                SizedBox(width: 6),
                Text(tr('شرح خانواده'),
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: Brand.navy)),
              ],
            ),
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 12.5, height: 2.1),
                children: proseSpans,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RelativesCard extends StatefulWidget {
  final Person p;
  const _RelativesCard({required this.p});

  @override
  State<_RelativesCard> createState() => _RelativesCardState();
}

class _RelativesCardState extends State<_RelativesCard> {
  final Set<String> _open = <String>{};

  String _nameOf(Person x) => displayNameFor(x,
      myId: Session.myId, isAdmin: Session.isAdmin, comparison: true);

  Person? _byId(String id) =>
      id.isEmpty ? null : AppData.instance.byId(id);

  Widget _drawer({
    required String key,
    required String title,
    required IconData icon,
    required List<Person> people,
    required String sonWord,
    required String daughterWord,
    required Color tint,
  }) {
    if (people.isEmpty) return const SizedBox.shrink();
    final isOpen = _open.contains(key);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEDE7DC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(
                () => isOpen ? _open.remove(key) : _open.add(key)),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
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
                  Text(trf('{0} نفر', [people.length]),
                      style: const TextStyle(
                          fontSize: 10, color: Brand.textMuted)),
                  const SizedBox(width: 4),
                  Icon(
                      isOpen
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: Brand.textMuted),
                ],
              ),
            ),
          ),
          if (isOpen) ...[
            const Divider(height: 6),
            for (final rel in people) _personWithKids(rel, sonWord, daughterWord),
          ],
        ],
      ),
    );
  }

  Widget _personWithKids(Person rel, String sonWord, String daughterWord) {
    final data = AppData.instance;
    final kids = data
        .childrenIds(rel.id)
        .map(_byId)
        .whereType<Person>()
        .where((x) => canSeePerson(x, Session.myId, Session.isAdmin))
        .toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => openView(context, PersonScreen(personId: rel.id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  UserAvatar(pid: rel.id, name: rel.displayName, radius: 13),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_nameOf(rel),
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.bold)),
                  ),
                  const Icon(Icons.chevron_left_rounded,
                      size: 16, color: Brand.textMuted),
                ],
              ),
            ),
          ),
          if (kids.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 21, bottom: 4),
              child: Wrap(
                spacing: 5,
                runSpacing: 4,
                children: [
                  for (final k in kids)
                    GestureDetector(
                      onTap: () =>
                          openView(context, PersonScreen(personId: k.id)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: const Color(0xFFE5DED2)),
                        ),
                        child: Text(
                          '${k.gender == 'Female' ? daughterWord : sonWord} ${_nameOf(k)}',
                          style: const TextStyle(
                              fontSize: 10.5, color: Brand.navy),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final p = widget.p;

    final father = _byId(p.fatherId);
    final mother = _byId(p.motherId);
    int byBirth(Person x, Person y) {
      final c = AppData.birthYearOrder(x).compareTo(AppData.birthYearOrder(y));
      return c != 0 ? c : x.displayName.compareTo(y.displayName);
    }

    final fatherSibs = father == null
        ? <Person>[]
        : data
            .siblingsIds(father.id)
            .map(_byId)
            .whereType<Person>()
            .where((x) => canSeePerson(x, Session.myId, Session.isAdmin))
            .toList()
          ..sort(byBirth);
    final motherSibs = mother == null
        ? <Person>[]
        : data
            .siblingsIds(mother.id)
            .map(_byId)
            .whereType<Person>()
            .where((x) => canSeePerson(x, Session.myId, Session.isAdmin))
            .toList()
          ..sort(byBirth);

    final uncles = fatherSibs.where((s) => s.gender != 'Female').toList();
    final auntsPat = fatherSibs.where((s) => s.gender == 'Female').toList();
    final unclesMat = motherSibs.where((s) => s.gender != 'Female').toList();
    final auntsMat = motherSibs.where((s) => s.gender == 'Female').toList();

    final hasRelatives =
        uncles.isNotEmpty ||
            auntsPat.isNotEmpty ||
            unclesMat.isNotEmpty ||
            auntsMat.isNotEmpty;

    if (!hasRelatives) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
                  Row(
              children: [
                Icon(Icons.family_restroom_rounded,
                    size: 16, color: Brand.teal),
                SizedBox(width: 6),
                Text(tr('عمو و عمه و خاله و دایی'),
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: Brand.navy)),
              ],
            ),
            const SizedBox(height: 10),
            _drawer(
              key: 'uncles',
              title: tr('عموها'),
              icon: Icons.male_rounded,
              people: uncles,
              sonWord: tr('پسرعمو'),
              daughterWord: tr('دخترعمو'),
              tint: const Color(0xFFF6FAF7),
            ),
            _drawer(
              key: 'auntsPat',
              title: tr('عمه‌ها'),
              icon: Icons.female_rounded,
              people: auntsPat,
              sonWord: tr('پسرعمه'),
              daughterWord: tr('دخترعمه'),
              tint: const Color(0xFFFAF6FA),
            ),
            _drawer(
              key: 'unclesMat',
              title: tr('دایی‌ها'),
              icon: Icons.male_rounded,
              people: unclesMat,
              sonWord: tr('پسردایی'),
              daughterWord: tr('دختردایی'),
              tint: const Color(0xFFF6FAF7),
            ),
            _drawer(
              key: 'auntsMat',
              title: tr('خاله‌ها'),
              icon: Icons.female_rounded,
              people: auntsMat,
              sonWord: tr('پسرخاله'),
              daughterWord: tr('دخترخاله'),
              tint: const Color(0xFFFAF6FA),
            ),
          ],
        ),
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
                child: Text('$badge',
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
        x != null && x.rootDistance != null ? tr('از نسل میر محمد خان') : null;

    // والدین
    final f = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
    final m = p.motherId.isNotEmpty ? data.byId(p.motherId) : null;
    final parentRows = <Widget>[
      if (f != null && canSeePerson(f, Session.myId, Session.isAdmin))
        row(f, tr('پدر'), badge: clanBadge(f)),
      if (m != null && canSeePerson(m, Session.myId, Session.isAdmin))
        row(m, tr('مادر'), badge: clanBadge(m)),
    ];

    bool canSee(Person x) => canSeePerson(x, Session.myId, Session.isAdmin);

    // فرزندان (فیلترشده با سیاست حریم بانوان زنده نسل جدید)
    final kids = data
        .childrenIds(p.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .where(canSee)
        .toList();

    // همسران: یک‌طرفه + دوطرفه + والدِ مقابلِ فرزندان (O(1))
    final rawSpousesList = data.spousesOf(p.id);
    final spouseMap = <String, Person?>{};
    for (final sp in rawSpousesList) {
      if (canSee(sp)) spouseMap[sp.id] = sp;
    }
    final spouses = spouseMap.entries.toList();

    final boxes = <Widget>[
      box(tr('پدر و مادر'), Icons.favorite_rounded, parentRows,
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
            row(sp, trf('همسر {0}', [i + 1]), badge: clanBadge(sp), boldName: true),
          ...ks.map((k) => row(
              k, k.gender == 'Female' ? tr('فرزند (دختر)') : tr('فرزند (پسر)'))),
        ];
        boxes.add(box(
            sp != null
                ? trf('همسر: {0}', [displayNameFor(sp, myId: Session.myId, isAdmin: Session.isAdmin)])
                : trf('همسر {0}', [i + 1]),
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
          tr('سایر فرزندان'),
          Icons.child_care_rounded,
          rest
              .map((k) => row(k,
                  k.gender == 'Female' ? tr('فرزند (دختر)') : tr('فرزند (پسر)')))
              .toList(),
          tint: const Color(0xFFFAFAF7)));
    } else {
      final sp = spouses.isNotEmpty ? spouses.first.value : null;
      if (sp != null) {
        boxes.add(box(
            tr('همسر'),
            Icons.favorite_rounded,
            [row(sp, tr('همسر'), badge: clanBadge(sp))],
            tint: const Color(0xFFFDFAF4)));
      } else if (rawSpousesList.isEmpty) {
        boxes.add(box(
            tr('همسر'),
            Icons.favorite_border_rounded,
                  [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  tr('همسری برای این فرد در شجره‌نامه ثبت نشده است. اگر اطلاعات را دارید از دکمهٔ «گزارش» ثبت کنید.'),
                  style: TextStyle(fontSize: 11, color: Brand.textMuted, height: 1.6),
                ),
              ),
            ],
            tint: const Color(0xFFFDFAF4)));
      }
      final boys = kids
          .where((k) => k.gender != 'Female')
          .map((k) => row(k, tr('فرزند (پسر)')))
          .toList();
      final girls = kids
          .where((k) => k.gender == 'Female')
          .map((k) => row(k, tr('فرزند (دختر)')))
          .toList();
      boxes.add(box(tr('پسران'), Icons.boy_rounded, boys,
          tint: const Color(0xFFF7FBFD)));
      boxes.add(box(tr('دختران'), Icons.girl_rounded, girls,
          tint: const Color(0xFFFDF7FB)));
    }

    // برادران و خواهران (کشویی برای افراد دارای همسر/فرزند)
    final sibs = data
        .siblingsIds(p.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .where(canSee)
        .toList();
    final bros = sibs.where((s) => s.gender != 'Female').toList();
    final sis = sibs.where((s) => s.gender == 'Female').toList();
    final hasOwnFamily = spouses.isNotEmpty || kids.isNotEmpty;

    boxes.add(box(
      tr('برادران'),
      Icons.male_rounded,
      bros.map((s) => row(s, tr('برادر'))).toList(),
      tint: const Color(0xFFF6FAF7),
      collapsible: hasOwnFamily,
      key: 'bros',
      trailing: hasOwnFamily
          ? Text(trf('{0} برادر', [bros.length]),
              style: const TextStyle(fontSize: 10, color: Brand.textMuted))
          : null,
    ));
    boxes.add(box(
      tr('خواهران'),
      Icons.female_rounded,
      sis.map((s) => row(s, tr('خواهر'))).toList(),
      tint: const Color(0xFFFAF6FA),
      collapsible: hasOwnFamily,
      key: 'sis',
      trailing: hasOwnFamily
          ? Text(trf('{0} خواهر', [sis.length]),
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
                _action(context, Icons.card_giftcard_rounded, tr('دعوت'), Brand.coral,
                    () => showInviteSheet(context, person)),
                _sep(),
              ],
              _action(context, Icons.warning_amber_rounded, tr('گزارش'),
                  const Color(0xFFB07D62), () {
                final note = TextEditingController();
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(
                        trf('گزارش مشکل: {0}', [displayNameFor(person, myId: Session.myId, isAdmin: Session.isAdmin)])),
                    content: TextField(
                      controller: note,
                      maxLines: 4,
                      decoration:       InputDecoration(
                          hintText: tr('مشکل یا اصلاح صحیح را بنویسید…')),
                    ),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child:       Text(tr('انصراف'))),
                      ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          final ok = await reportPersonProblem(
                              person, note.text.trim());
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(ok
                                  ? tr('گزارش برای مدیر ارسال شد ✓')
                                  : tr('ارسال ممکن نشد'))));
                        },
                        child:       Text(tr('ارسال گزارش')),
                      ),
                    ],
                  ),
                );
              }),
              _sep(),
              if (full) ...[
                _action(context, Icons.badge_rounded, tr('شناسنامه'), Brand.plum,
                    () {
                  openView(context, CardScreen(personId: person.id));
                }),
                _sep(),
              ],
              _action(context, Icons.chat_bubble_rounded, tr('پیام'), Brand.teal,
                  () {
                final perm = canChatWith(person, Session.myId, Session.isAdmin);
                if (!perm.allowed) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(perm.reason)),
                  );
                  return;
                }
                goToChatDm(context, person.id);
              }),
              _sep(),
              _action(
                  context, Icons.compare_arrows_rounded, tr('نسبت'), Brand.teal,
                  () {
                openView(context, RelationScreen(initialA: person.id));
              }),
            ],
          ),
      ),
    );
  }

  Widget _sep() => Container(
      width: 1, height: 30, color: const Color(0xFFE8E2D9));

  Widget _action(BuildContext context, IconData icon, String label, Color color,
      VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 21, color: color),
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
    // گرادیان و گوشه‌گردی توسط _CollapsingHeaderDelegate کشیده می‌شود
    return Container(
      padding: EdgeInsets.fromLTRB(
          12, MediaQuery.of(context).padding.top + 2, 12, 11),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(Icons.arrow_forward_rounded,
                    color: Colors.white, size: 23),
                onPressed: () => backView(context),
              ),
            ],
          ),
          CircleAvatar(
            radius: 23,
            backgroundColor: Colors.white.withOpacity(0.2),
            child: isFemale
                ? const Icon(Icons.person_rounded,
                    color: Colors.white, size: 24)
                : Text(
                    p.displayName.characters.first,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold),
                  ),
          ),
          const SizedBox(height: 5),
          Text(
            isFemale ? tr('بانوی خانواده') : p.displayName,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 3),
          Text(
            isFemale
                ? tr('به حریم خصوصی بانوان، نام و جزئیات فقط برای بستگان درجه ۱ تا ۴ نمایش داده می‌شود')
                : tr('اطلاعات شناسایی محدود — جزئیات کامل فقط برای بستگان درجه ۱ تا ۴'),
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
        rows.add(_row(tr('نام پدر'), father.displayName));
      }
      final brothers = data
          .siblingsIds(p.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((s) => s.gender == 'Male' && s.name.isNotEmpty)
          .map((s) => shortName(s.displayName))
          .toList();
      if (brothers.isNotEmpty) {
        rows.add(_row(tr('نام برادران'), brothers.join('، ')));
      }
    }
    if (p.surnameAtBirth.isNotEmpty) {
      rows.add(_row(tr('اهل'), soraniIfCkb(p.surnameAtBirth)));
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
                  Row(
              children: [
                Icon(Icons.badge_rounded, size: 18, color: Brand.navy),
                SizedBox(width: 8),
                Text(tr('اطلاعات شناسایی'),
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty)
                    Text(tr('اطلاعاتی ثبت نشده است'),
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
    final myPerson = myId.isEmpty ? null : AppData.instance.byId(myId);
    final isDirect = myPerson != null && isDirectFamily(myPerson, target);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.link_rounded, size: 18, color: Brand.teal),
                const SizedBox(width: 8),
                Text(isDirect ? tr('رابطهٔ خانوادگی') : tr('نقطه‌ی اشتراک شما'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 10),
            if (myId.isEmpty)
                    Text(tr('برای مشاهده‌ی نسبت، وارد حساب خود شوید.'),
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
                  Row(
              children: [
                Icon(Icons.account_tree_rounded, size: 18, color: Brand.navy),
                SizedBox(width: 8),
                Text(tr('نردبان شجره تا میر محمد خان'),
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

/// کارت وضعیت حضور، آخرین بازدید، آمار ورود و زنجیرهٔ دعوت در پروفایل اصلی شخص
class _PresenceStatsCard extends StatelessWidget {
  final String personId;
  const _PresenceStatsCard({required this.personId});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: PresenceService.version,
      builder: (ctx, _, __) {
        final rec = PresenceService.recordOfSync(personId);
        final hasEntered = rec != null && rec.hasEverEntered;
        final isOn = hasEntered && rec.isOnlineNow();
        final statusText = PresenceService.formatStatus(rec);
        final statusColor = isOn
            ? const Color(0xFF16A34A)
            : (hasEntered ? const Color(0xFF0284C7) : Brand.textMuted);

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: isOn
                            ? const Color(0xFF22C55E)
                            : (hasEntered ? const Color(0xFF38BDF8) : const Color(0xFFCBD5E1)),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                          Expanded(
                      child: Text(
                        tr('وضعیت حضور و فعالیت در برنامه'),
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: statusColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                if (hasEntered) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      _statPill(tr('کل ورودها'), trf('{0} بار', [toFaDigits(rec.totalOpens)])),
                      _statPill(tr('روزهای فعال'), trf('{0} روز', [toFaDigits(rec.activeDays.length)])),
                      if (rec.distinctDeviceCount > 0)
                        _statPill(tr('دستگاه‌ها'), trf('{0} گوشی', [toFaDigits(rec.distinctDeviceCount)])),
                      if (rec.device.isNotEmpty)
                        _statPill(tr('سیستم'), rec.device),
                    ],
                  ),
                  if (rec.firstSeen > 0 || rec.entryMethod.isNotEmpty || rec.inviterId.isNotEmpty) ...[
                    const Divider(height: 16),
                    if (rec.firstSeen > 0)
                      Text(
                        trf('اولین ورود: {0}', [FundRegistry.faJalaliDateTime(DateTime.fromMillisecondsSinceEpoch(rec.firstSeen))]),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Brand.textMuted,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    if (Session.isAdmin && rec.entryMethod.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          trf('روش ورود: {0}', [rec.entryMethod]),
                          style: const TextStyle(fontSize: 11.5, color: Brand.textMuted),
                        ),
                      ),
                    if (Session.isAdmin && rec.inviterId.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: InkWell(
                          onTap: rec.inviterId == 'ADMIN'
                              ? null
                              : () => openView(context, PersonScreen(personId: rec.inviterId)),
                          child: Text(
                            rec.inviterId == 'ADMIN'
                                ? tr('دعوت‌شده توسط: مدیر برنامه')
                                : trf('دعوت‌شده توسط: {0} ↗', [AppData.instance.byId(rec.inviterId)?.displayName ?? rec.inviterId]),
                            style: TextStyle(
                              fontSize: 11.8,
                              fontWeight: FontWeight.bold,
                              color: rec.inviterId == 'ADMIN'
                                  ? const Color(0xFF7C3AED)
                                  : const Color(0xFF0284C7),
                            ),
                          ),
                        ),
                      ),
                  ],
                ] else ...[
                  const SizedBox(height: 6),
                        Text(
                    tr('این شخص تاکنون هیچ‌وقت وارد برنامه نشده است.'),
                    style: TextStyle(fontSize: 11.5, color: Brand.textMuted),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _statPill(String k, String v) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(k, style: const TextStyle(fontSize: 10, color: Brand.textMuted)),
          Text(
            v,
            style: const TextStyle(
              fontSize: 12.2,
              fontWeight: FontWeight.bold,
              color: Brand.navy,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
}
