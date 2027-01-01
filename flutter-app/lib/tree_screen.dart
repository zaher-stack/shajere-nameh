import 'dart:async';
import 'i18n.dart';
import 'dart:math';

import 'package:flutter/material.dart';

import 'data.dart';
import 'kinship.dart' show kinship;
import 'session.dart';
import 'theme.dart';
import 'tree_match.dart';
import 'tree_lineage.dart';
import 'tree_scope.dart';
import 'tree_store.dart';
import 'tree_chart_screen.dart' deferred as tree_chart_screen;

// نگاشت رنگ‌های این صفحه به پالت برند
const brandBg = Brand.bg;
const brandInk = Brand.navy;
const brandInkOn = Colors.white;
const brandInkSub = Color(0xFFC7D2D9);
const brandGreen = Brand.teal;
const brandGold = Brand.gold;

/// صفحهٔ اصلی شجره‌نامه: معرفی ← سوال مجرد/متاهل ← لیست قسمت‌ها
/// ← روستا ← جشن پایان.
class TreeScreen extends StatefulWidget {
  const TreeScreen({super.key});

  @override
  State<TreeScreen> createState() => _TreeScreenState();
}

class _TreeScreenState extends State<TreeScreen> {
  TreeProgress? p;
  final villageCtrl = TextEditingController();
  String err = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prog = await TreeStore.load();
    unawaited(TreeStore.flushReports(prog));
    if (!mounted) return;
    setState(() {
      p = prog;
      villageCtrl.text =
          prog.village.isNotEmpty ? prog.village : _meBirthPlace();
    });
    _maybeCelebrate();
  }

  @override
  void dispose() {
    villageCtrl.dispose();
    super.dispose();
  }

  Person? get me => AppData.instance.byId(Session.myId);

  String _meBirthPlace() {
    final m = me;
    return m?.birthPlace ?? '';
  }

  void _maybeCelebrate() {
    final prog = p;
    if (prog == null) return;
    if (prog.marital != -1 &&
        prog.villageAsked == 1 &&
        prog.totalOpen == 0 &&
        prog.celebrating == 0) {
      prog.celebrating = 1;
      TreeStore.save();
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const CelebrationScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final prog = p;
    if (prog == null) {
      return const Scaffold(
        backgroundColor: brandBg,
        body: Center(child: CircularProgressIndicator(color: brandGreen)),
      );
    }
    return Scaffold(
      backgroundColor: brandBg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _chartLauncher(),
              if (prog.intro == 0)
                _introCard(prog)
              else if (prog.marital == -1)
                _maritalCard(prog)
              else
                ..._mainList(prog),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chartLauncher() {
    return Card(
      color: brandInk,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: brandGreen.withOpacity(.18),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(Icons.account_tree_rounded,
                  color: brandGreen, size: 28),
            ),
            const SizedBox(width: 12),
                  Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('چارت شجره‌نامه'),
                      style: TextStyle(
                          color: brandInkOn,
                          fontSize: 16,
                          fontWeight: FontWeight.bold)),
                  SizedBox(height: 4),
                  Text(tr('نمودار تعاملی · خانواده، پدری و مادری'),
                      style: TextStyle(color: brandInkSub, fontSize: 11.5)),
                ],
              ),
            ),
            IconButton.filled(
              tooltip: tr('باز کردن چارت شجره‌نامه'),
              style: IconButton.styleFrom(
                  backgroundColor: brandGreen, foregroundColor: Colors.white),
              onPressed: () async {
                  try {
                    await tree_chart_screen.loadLibrary();
                  } catch (_) {
                    return;
                  }
                  if (!context.mounted) return;
                  Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) => tree_chart_screen.TreeChartScreen()));
                },
              icon: const Icon(Icons.open_in_full_rounded),
            ),
          ],
        ),
      ),
    );
  }

  // ── معرفی ────────────────────────────────────────────────────────
  Widget _introCard(TreeProgress prog) {
    return Card(
      color: brandInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '🌳',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 44),
            ),
            const SizedBox(height: 12),
                  Text(
              tr('کاربر عزیز، مارو در تکمیل شجره‌نامه یاری کن'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: brandInkOn,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
                  Text(
              tr('این مصاحبه قدم‌به‌قدم پیش می‌رود؛ بعد از هر پاسخ، مرحلهٔ بعدی ') +
              tr('بلافاصله باز می‌شود و در هر زمان می‌توانید برگردید و ادامه دهید. ') +
              tr('پاسخ‌های شما فقط برای مغایرت‌ها به مدیر گزارش می‌شود.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: brandInkSub, fontSize: 13.5, height: 1.7),
            ),
            const SizedBox(height: 18),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: brandGreen, foregroundColor: brandInkOn),
              onPressed: () async {
                prog.intro = 1;
                await TreeStore.save();
                setState(() {});
              },
              child:       Text(tr('شروع'),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  // ── سوال مجرد/متاهل ─────────────────────────────────────────────
  Widget _maritalCard(TreeProgress prog) {
    return Card(
      color: brandInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
                  Text(
              tr('آیا متاهل هستید؟'),
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: brandInkOn, fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
                  Text(
              tr('بر اساس پاسخ شما، قسمت‌های مصاحبه مشخص می‌شود:\n') +
              tr('مجرد ← شجره پدری و مادری\nمتاهل ← خانواده خود، پدری و مادری'),
              textAlign: TextAlign.center,
              style: TextStyle(color: brandInkSub, fontSize: 13, height: 1.7),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: brandGreen,
                        foregroundColor: brandInkOn),
                    onPressed: () => _answerMarital(prog, 1),
                    child:       Text(tr('متاهل هستم')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: brandInkSub,
                        side: const BorderSide(color: brandInkSub)),
                    onPressed: () => _answerMarital(prog, 0),
                    child:       Text(tr('مجرد هستم')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _answerMarital(TreeProgress prog, int v) async {
    TreeStore.pushUndo(prog);
    prog.marital = v;
    // ساخت صف شاخه‌ها
    final m = me;
    final uid = m?.id ?? Session.myId;
    if (v == 1) {
      prog.queue = [
        TreeStore.newNode(
            kind: 'marriedin',
            section: 'family',
            slotAnchor: uid,
            slotField: 'pid',
            depth: 1),
        TreeStore.newNode(
            kind: 'self', section: 'family', personId: uid, depth: 0),
      ];
    }
    final fatherNode = TreeStore.newNode(
        kind: 'ancestry',
        section: 'paternal',
        slotAnchor: uid,
        slotField: 'f',
        depth: 1);
    final sibNode = TreeStore.newNode(
        kind: 'siblist',
        section: 'paternal',
        slotAnchor: uid,
        slotField: 'self',
        personId: uid,
        depth: 0);
    final motherNode = TreeStore.newNode(
        kind: 'ancestry',
        section: 'maternal',
        slotAnchor: uid,
        slotField: 'm',
        depth: 1);
    prog.queue.addAll([fatherNode, sibNode, motherNode]);
    await TreeStore.save();
    if (!mounted) return;
    setState(() {});
  }

  // ── لیست قسمت‌ها + روستا + پایان ─────────────────────────────────
  List<Widget> _mainList(TreeProgress prog) {
    final out = <Widget>[];
    out.add(Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 4),
      child: Row(
        children: [
          const Text('🌳', style: TextStyle(fontSize: 22, color: brandGreen)),
          const SizedBox(width: 8),
                Expanded(
            child: Text(tr('مصاحبهٔ شجره‌نامه'),
                style: TextStyle(
                    color: brandInk,
                    fontSize: 20,
                    fontWeight: FontWeight.bold)),
          ),
          if (prog.totalOpen > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: brandInkSub.withOpacity(.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                  trf('{0} شاخهٔ ناتمام{1}', [prog.totalOpen, prog.totalDeferred > 0 ? trf(' · {0} برای بعد', [prog.totalDeferred]) : '']),
                  style: const TextStyle(color: brandInkSub, fontSize: 12)),
            ),
        ],
      ),
    ));

    // روستا — فقط بعد از بسته شدن همه شاخه‌ها
    if (prog.villageReady) out.add(_villageCard(prog));

    for (final s in prog.sections) {
      out.add(_sectionCard(prog, s));
    }

    if (prog.allDone) {
      out.add(const SizedBox(height: 8));
      out.add(Card(
        color: brandGreen.withOpacity(.15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child:       Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            children: [
              Text('🎉', style: TextStyle(fontSize: 34)),
              SizedBox(height: 6),
              Text(tr('شجره‌نامه شما تکمیل شد!'),
                  style: TextStyle(
                      color: brandInk,
                      fontSize: 17,
                      fontWeight: FontWeight.bold)),
              SizedBox(height: 4),
              Text(
                  tr('از این پس از منوی «بیشتر» در دسترس است — نسبت به جایگاه خودش بازگشت.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: brandInkSub, fontSize: 13)),
            ],
          ),
        ),
      ));
    }
    return out;
  }

  Future<void> _openSectionInterview(String section,
      {TNode? resumeTask}) async {
    final progress = p;
    if (progress == null) return;
    if (resumeTask != null && resumeTask.deferred) {
      TreeStore.pushUndo(progress);
      TreeStore.resume(resumeTask);
      await TreeStore.save();
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TreeInterviewScreen(
        section: section,
        startNodeId: resumeTask?.id,
      ),
    ));
    if (!mounted) return;
    await _load();
  }

  Widget _sectionCard(TreeProgress prog, String s) {
    final open = prog.openCount(s);
    final active = prog.activeCount(s);
    final deferredCount = prog.deferredCount(s);
    final firstDeferred = prog.firstDeferredInSection(s);
    final done = open == 0 && prog.sectionsBuilt;
    final title = TreeProgress.sectionTitle(s);
    return Card(
      color: brandInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  done
                      ? Icons.check_circle
                      : deferredCount > 0
                          ? Icons.pause_circle_outline_rounded
                          : Icons.account_tree,
                  color: done
                      ? brandGold
                      : deferredCount > 0
                          ? brandGold
                          : brandInkSub,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          color: brandInkOn,
                          fontSize: 16.5,
                          fontWeight: FontWeight.bold)),
                ),
                Text(
                  done
                      ? tr('تکمیل ✓')
                      : active == 0 && deferredCount > 0
                          ? trf('{0} نگه‌داشته‌شده', [deferredCount])
                          : trf('{0} شاخه باز', [open]),
                  style: TextStyle(
                      color:
                          done || deferredCount > 0 ? brandGold : brandInkSub,
                      fontSize: 12.5),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (deferredCount > 0) ...[
              Text(
                trf('{0} شاخه موقتاً کنار گذاشته شده؛ پاسخ‌ها و مرحلهٔ فعلی آن‌ها حفظ شده است.', [deferredCount]),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: brandInkSub, fontSize: 12, height: 1.6),
              ),
              const SizedBox(height: 8),
            ],
            if (!done)
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: brandGreen, foregroundColor: brandInkOn),
                onPressed: () => _openSectionInterview(
                  s,
                  resumeTask: active == 0 ? firstDeferred : null,
                ),
                child: Text(
                  active == 0 && firstDeferred != null
                      ? tr('ادامهٔ شاخهٔ کنارگذاشته‌شده')
                      : deferredCount == 0 &&
                              open ==
                                  prog.queue
                                      .where((n) => n.section == s)
                                      .length &&
                              prog.queue.where((n) => n.section == s).isNotEmpty
                          ? tr('شروع')
                          : tr('ادامه'),
                ),
              ),
            if (!done && active > 0 && firstDeferred != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _openSectionInterview(
                  s,
                  resumeTask: firstDeferred,
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label:       Text(tr('ادامهٔ شاخهٔ نگه‌داشته‌شده')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: brandGold,
                  side: BorderSide(color: brandGold.withValues(alpha: .7)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _villageCard(TreeProgress prog) {
    return Card(
      color: brandInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
                  Text(tr('مرحلهٔ پایانی: شناخته‌شده‌ترین روستا یا منطقه'),
                style: TextStyle(
                    color: brandInkOn,
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
                  Text(
              tr('روستا یا منطقه‌ای که خانواده‌تان به آن شناخته می‌شود را بنویسید.'),
              style: TextStyle(color: brandInkSub, fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: villageCtrl,
              textDirection: TextDirection.rtl,
              onChanged: (value) {
                prog.village = value;
                unawaited(TreeStore.save().catchError((Object _) {}));
              },
              decoration: InputDecoration(
                hintText: tr('مثلاً: بیگ‌زاده‌کلا'),
                hintStyle: const TextStyle(color: brandInkSub),
                filled: true,
                fillColor: brandInkSub.withOpacity(.1),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                errorText: err.isEmpty ? null : err,
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: brandGreen, foregroundColor: brandInkOn),
              onPressed: () async {
                final v = villageCtrl.text.trim();
                if (v.isEmpty) {
                  setState(() => err = tr('لطفاً روستا یا منطقه را بنویسید'));
                  return;
                }
                TreeStore.pushUndo(prog);
                prog.village = v;
                prog.villageAsked = 1;
                await TreeStore.save();
                if (!mounted) return;
                setState(() => err = '');
                _maybeCelebrate();
              },
              child:       Text(tr('ثبت و پایان')),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// مصاحبهٔ قدم‌به‌قدم یک قسمت
// ═══════════════════════════════════════════════════════════════════

class _CandidateChoice {
  final Person? person;
  final bool continueWithTypedName;
  const _CandidateChoice({this.person, this.continueWithTypedName = false});
}

class TreeInterviewScreen extends StatefulWidget {
  final String section;
  final String? startNodeId;
  final bool returnToChart;
  const TreeInterviewScreen({
    super.key,
    required this.section,
    this.startNodeId,
    this.returnToChart = false,
  });

  @override
  State<TreeInterviewScreen> createState() => _TreeInterviewScreenState();
}

class _TreeInterviewScreenState extends State<TreeInterviewScreen>
    with WidgetsBindingObserver {
  TreeProgress? p;
  TNode? node;
  String? activeNodeId;
  late String activeSection;
  TreeMatcher? matcher;
  TreeScope? scope;
  bool privacyBlocked = false;
  String err = '';

  // ورودی‌ها
  String nameVal = '';
  bool nameShowTree = false;
  String parentVal = '';
  bool parentShowTree = false;
  String spVal = '';
  String surnameVal = '';
  bool surnameShowTree = false;
  String listVal = '';
  bool _returningToPreviousPage = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    activeSection = widget.section;
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _persistCurrentInput();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _persistCurrentInput();
    super.dispose();
  }

  Future<void> _load() async {
    final prog = await TreeStore.load();
    final targetId = widget.startNodeId;
    if (targetId != null) {
      for (final candidate in prog.queue) {
        if (candidate.id == targetId && candidate.deferred && !candidate.done) {
          TreeStore.pushUndo(prog);
          TreeStore.resume(candidate);
          await TreeStore.save();
          break;
        }
      }
    }
    unawaited(TreeStore.flushReports(prog));
    matcher = TreeMatcher(AppData.instance);
    scope = TreeScope(rootId: Session.myId, data: AppData.instance);
    activeNodeId = widget.startNodeId;
    if (!mounted) return;
    setState(() {
      p = prog;
      _bindNode();
    });
  }

  Person? _byId(String id) => id.isEmpty ? null : AppData.instance.byId(id);

  /// شخصِ مقصد جایگاهِ این نود
  Person? _occupantOf(TNode n) {
    if (n.personId.isNotEmpty) {
      final p = _byId(n.personId);
      if (p != null) return p;
    }
    if (n.aux['ignoreSlotOccupant'] == '1') return null;
    final anchor = _byId(n.slotAnchor);
    if (anchor == null) return null;
    switch (n.slotField) {
      case 'f':
        return anchor.fatherId.isNotEmpty ? _byId(anchor.fatherId) : null;
      case 'm':
        return anchor.motherId.isNotEmpty ? _byId(anchor.motherId) : null;
      case 'pid':
        final partnerId = AppData.instance.partnerIdOf(anchor.id);
        return partnerId == null ? null : _byId(partnerId);
    }
    return null;
  }

  Person? _anchorPerson() => _byId(node?.slotAnchor ?? '');

  String _anchorName() {
    final n = node;
    final a = _anchorPerson();
    if (a != null) return a.displayName;
    if (n != null && n.slotAnchor.startsWith('draft:')) {
      final id = n.slotAnchor.substring('draft:'.length);
      for (final draft in p?.queue ?? const <TNode>[]) {
        if (draft.id == id) {
          return draft.name.isNotEmpty
              ? draft.name
              : (draft.prefill.isNotEmpty ? draft.prefill : tr('این شخص'));
        }
      }
    }
    if (n != null && n.slotAnchor.startsWith('draft-spouse:')) {
      final id = n.slotAnchor.substring('draft-spouse:'.length);
      for (final draft in p?.queue ?? const <TNode>[]) {
        if (draft.id == id) return draft.aux['spName'] ?? tr('همسر');
      }
    }
    if ((n?.slotField ?? '') == 'self') return tr('شما');
    return tr('این شخص');
  }

  /// برچسب نقش نود (برای عنوان گام‌ها)
  String _roleLabel() {
    final n = node;
    if (n == null) return '';
    switch (n.slotField) {
      case 'f':
        return trf('پدر {0}', [_anchorName()]);
      case 'm':
        return trf('مادر {0}', [_anchorName()]);
      case 'pid':
        return trf('همسر {0}', [_anchorName()]);
      case 'child':
        return trf('فرزند {0}', [_anchorName()]);
      case 'sib':
        return trf('خواهر/برادر {0}', [_anchorName()]);
      default:
        return n.name.isNotEmpty
            ? n.name
            : (n.prefill.isNotEmpty ? n.prefill : _anchorName());
    }
  }

  String _personName() {
    final n = node;
    if (n == null) return '';
    if (n.name.isNotEmpty) return n.name;
    if (n.prefill.isNotEmpty) return n.prefill;
    return _roleLabel();
  }

  String _confirmationRole(TNode n) {
    if (n.kind == 'chartperson') return tr('این فرد');
    if (n.slotField == 'self' && n.personId == Session.myId) {
      return tr('خودِ شما');
    }
    return _roleForField(n.slotField, _anchorPerson());
  }

  String _nameConfirmationQuestion(TNode n, Person candidate) {
    final identity = _identityLabel(candidate);
    final relation = switch (n.slotField) {
      'f' => trf('نام پدرِ {0}', [_anchorName()]),
      'm' => trf('نام مادرِ {0}', [_anchorName()]),
      'pid' => trf('نام همسرِ {0}', [_anchorName()]),
      'child' => trf('نام فرزندِ {0}', [_anchorName()]),
      'sib' => trf('نام خواهر یا برادرِ {0}', [_anchorName()]),
      _ => trf('نام {0}', [_confirmationRole(n)]),
    };
    return trf('آیا {0} «{1}» است؟', [relation, identity]);
  }

  bool _nameNeedsCorrection(TNode n) =>
      (n.aux['rejectedTreePersonId'] ?? '').isNotEmpty;

  bool _parentNeedsCorrection(TNode n) =>
      (n.aux['rejected_${n.step}'] ?? '').isNotEmpty;

  String _userName() =>
      AppData.instance.byId(Session.myId)?.displayName ?? tr('شما');

  String _identityLabel(Person person) {
    final currentScope = scope;
    if (currentScope == null || !currentScope.canSee(person.id)) {
      return tr('اطلاعات محفوظ');
    }
    final name = currentScope.nameFor(person);
    // Name-only direct ancestors must not leak their parents or other details.
    if (!currentScope.canSeeDetails(person.id)) return name;
    final father =
        person.fatherId.isEmpty ? null : AppData.instance.byId(person.fatherId);
    if (father != null && currentScope.canSee(father.id)) {
      return trf('{0}، فرزند {1}', [name, currentScope.nameFor(father)]);
    }
    return name;
  }

  List<String> _familyDetails(Person person) {
    final currentScope = scope;
    if (currentScope == null || !currentScope.canSeeDetails(person.id)) {
      return const <String>[];
    }
    final details = <String>[];
    final father =
        person.fatherId.isEmpty ? null : AppData.instance.byId(person.fatherId);
    if (father != null && currentScope.canSee(father.id)) {
      details.add(trf('پدر: {0}', [currentScope.nameFor(father)]));
    }
    final mother =
        person.motherId.isEmpty ? null : AppData.instance.byId(person.motherId);
    if (mother != null && currentScope.canSee(mother.id)) {
      details.add(trf('مادر: {0}', [currentScope.nameFor(mother)]));
    }
    final clanId = person.subClanId;
    if (clanId != null) {
      final clan = AppData.instance.clanById(clanId);
      if (clan != null && clan.name.trim().isNotEmpty) {
        details.add(trf('شاخهٔ طایفه: {0}', [clan.name]));
      }
    }
    return details;
  }

  Widget _familyDetailsPanel(Person person, {bool onLightSurface = false}) {
    final details = _familyDetails(person);
    if (details.isEmpty) return const SizedBox.shrink();
    final textColor = onLightSurface ? Brand.navy : brandInkOn;
    final borderColor = onLightSurface
        ? Brand.teal.withOpacity(.25)
        : brandInkSub.withOpacity(.25);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: onLightSurface
            ? Brand.teal.withOpacity(.08)
            : Colors.white.withOpacity(.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final detail in details)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                detail,
                textAlign: TextAlign.right,
                style:
                    TextStyle(color: textColor, fontSize: 12.5, height: 1.45),
              ),
            ),
        ],
      ),
    );
  }

  String _kinshipToUser(Person person) {
    final me = AppData.instance.byId(Session.myId);
    if (me == null) return tr('نامشخص');
    if (me.id == person.id) return tr('خود شما');
    try {
      return kinship(me, person, you: tr('شما')).term;
    } catch (_) {
      return tr('خویشاوند');
    }
  }

  String _roleForField(String field, Person? anchor) {
    String anchorName;
    if (anchor != null) {
      anchorName = scope?.nameFor(anchor) ?? anchor.displayName;
    } else {
      final current = node;
      final isParentQuestion = current != null &&
          <String>{'father', 'mother', 'spFather', 'spMother'}
              .contains(current.step);
      if (isParentQuestion && (field == 'f' || field == 'm')) {
        anchorName = current.step.startsWith('sp')
            ? (current.aux['spName']?.isNotEmpty == true
                ? current.aux['spName']!
                : tr('همسر'))
            : _personName();
      } else {
        anchorName = _anchorName();
      }
    }
    switch (field) {
      case 'f':
        return trf('پدرِ {0}', [anchorName]);
      case 'm':
        return trf('مادرِ {0}', [anchorName]);
      case 'pid':
        return trf('همسرِ {0}', [anchorName]);
      case 'child':
        return trf('فرزندِ {0}', [anchorName]);
      case 'sib':
        return trf('خواهر یا برادرِ {0}', [anchorName]);
      case 'self':
        if (node?.kind == 'chartperson') return tr('این فرد');
        if (node?.personId == Session.myId || anchor?.id == Session.myId) {
          return tr('خودِ شما');
        }
        return anchorName;
      default:
        return anchorName;
    }
  }

  List<String> _lineageSegments(TNode task) {
    final currentScope = scope;
    final progress = p;
    if (currentScope == null || progress == null) return const <String>[];
    final step = task.step;
    final isParentStep = <String>{
      'father',
      'mother',
      'spFather',
      'spMother',
    }.contains(step);
    return TreeLineageBuilder(
      data: AppData.instance,
      progress: progress,
      scope: currentScope,
      rootId: Session.myId,
    ).forTask(
      task,
      step: step,
      occupant: _occupantOf(task),
      knownParent: isParentStep ? _parentOccupant(task, step) : null,
      pendingName: step == 'name'
          ? nameVal
          : step == 'spName'
              ? spVal
              : '',
      pendingParentName: isParentStep ? parentVal : '',
    );
  }

  Widget _lineagePanel(TNode task) {
    final segments = _lineageSegments(task);
    if (segments.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: brandGreen.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: brandGreen.withValues(alpha: .52)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.route_rounded, color: brandGreen, size: 17),
              const SizedBox(width: 7),
                    Expanded(
                child: Text(
                  tr('مسیر رابطه‌ها تا این مرحله'),
                  style: TextStyle(
                      color: brandInkOn,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
                Text(
            tr('مسیر از پروفایل تا این فرد؛ پیش‌نویس‌های پیشنهادی با برچسب «پیشنهادی» از رابطه‌های ثبت‌شده جدا می‌شوند.'),
            style: TextStyle(color: brandInkSub, fontSize: 10.5, height: 1.5),
          ),
          const SizedBox(height: 10),
          Wrap(
            textDirection: TextDirection.rtl,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 7,
            runSpacing: 8,
            children: [
              for (var i = 0; i < segments.length; i++) ...[
                if (i > 0)
                  const Text(
                    '←',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                        color: brandGreen,
                        fontSize: 17,
                        fontWeight: FontWeight.bold),
                  ),
                Container(
                  constraints: const BoxConstraints(maxWidth: 430),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(
                    color: i == 0
                        ? brandGreen.withValues(alpha: .2)
                        : Colors.white.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    segments[i],
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: brandInkOn,
                      fontSize: 12,
                      height: 1.45,
                      fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Future<_CandidateChoice?> _askSimilarCandidate({
    required MatchResult match,
    required String entered,
    required String field,
    required Person? anchor,
  }) async {
    final currentScope = scope;
    if (currentScope == null || match.candidateIds.isEmpty) return null;
    final candidates = match.candidateIds
        .map((id) => AppData.instance.byId(id))
        .whereType<Person>()
        .where((person) => currentScope.canSee(person.id))
        .toList();
    if (candidates.isEmpty) {
      return const _CandidateChoice(continueWithTypedName: true);
    }
    final role = _roleForField(field, anchor);
    return showDialog<_CandidateChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title:       Text(tr('فرد یا نام مشابه در شجره پیدا شد')),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(trf('شما «{0}» را برای {1} وارد کردید.', [entered, role])),
                const SizedBox(height: 6),
                Text(
                  trf('آیا یکی از افراد زیر همان شخص است و همین نسبت را با {0} دارد؟ ', [role]) +
                  tr('نام پدر، مادر و شاخهٔ طایفه در صورت ثبت‌شدن زیر نام هر فرد آمده است. ') +
                  tr('اگر هیچ‌کدام نیست، نام واردشده را نگه دارید؛ نام والدین در گام‌های بعد پرسیده می‌شود.'),
                  style: const TextStyle(height: 1.6),
                ),
                const SizedBox(height: 8),
                for (final person in candidates)
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(ctx).pop(
                        _CandidateChoice(person: person),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _identityLabel(person),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'نسبت با ${_userName()}: ${_kinshipToUser(person)}\n'
                              'جایگاه مورد سؤال: $role',
                              style: const TextStyle(fontSize: 12, height: 1.5),
                            ),
                            _familyDetailsPanel(person, onLightSurface: true),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(
              const _CandidateChoice(continueWithTypedName: true),
            ),
            child:       Text(tr('هیچ‌کدام؛ نام واردشده فرد دیگری است')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child:       Text(tr('برگشت و اصلاح')),
          ),
        ],
      ),
    );
  }

  void _bindNode() {
    final prog = p;
    final privacy = scope;
    if (prog == null || privacy == null) return;
    TNode? n;
    final targetId = activeNodeId;
    if (targetId != null) {
      for (final candidate in prog.queue) {
        if (candidate.id == targetId && !candidate.done) {
          n = candidate;
          break;
        }
      }
    } else {
      for (final candidate in prog.queue) {
        if (candidate.section == activeSection &&
            !candidate.done &&
            !candidate.deferred &&
            privacy.canInterview(candidate)) {
          n = candidate;
          break;
        }
      }
    }
    if (n == null) {
      privacyBlocked = prog.queue.any((candidate) =>
          candidate.section == activeSection &&
          !candidate.done &&
          !privacy.canInterview(candidate));
      node = null;
      return;
    }
    if (n.step == '__pending_finish__') {
      privacyBlocked = false;
      node = n;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            node?.id == n!.id &&
            node?.step == '__pending_finish__') {
          _finishNode();
        }
      });
      return;
    }
    privacy.stampTask(n);
    final allowed = privacy.permittedSteps(n);
    if (!privacy.canInterview(n) || allowed.isEmpty) {
      privacyBlocked = true;
      node = n;
      return;
    }
    privacyBlocked = false;
    if (!allowed.contains(n.step)) n.step = allowed.first;
    node = n;
    err = '';
    // بازیابی وضعیت گام جاری (ادامه پس از خروج/برگشت)
    final occ = _occupantOf(n);
    nameVal = n.name;
    final savedNameDraft = n.aux[_draftInputKey('name')] ?? '';
    final rejectedNameId = n.aux['rejectedTreePersonId'] ?? '';
    nameShowTree = n.step == 'name' &&
        n.name.isEmpty &&
        occ != null &&
        savedNameDraft.trim().isEmpty &&
        rejectedNameId != occ.id;
    if (n.step == 'name' && !nameShowTree && n.name.isEmpty) {
      nameVal = n.aux[_draftInputKey('name')] ?? n.prefill;
    }
    parentVal = n.aux[_draftInputKey(n.step)] ?? '';
    parentShowTree = false;
    if ((n.step == 'father' ||
            n.step == 'mother' ||
            n.step == 'spFather' ||
            n.step == 'spMother') &&
        occ != null) {
      final target = _parentOccupant(n, n.step);
      final rejectedParentId = n.aux['rejected_${n.step}'] ?? '';
      if (target != null && rejectedParentId != target.id) {
        parentShowTree = true;
        if (parentVal.isEmpty) parentVal = target.name;
      }
    }
    surnameVal = n.aux[_draftInputKey(n.step)] ??
        (n.step == 'spSurname' ? n.aux['spSurname'] ?? '' : n.surname);
    surnameShowTree = n.step == 'surname' && n.surname.isEmpty && occ != null;
    if (surnameShowTree && occ != null && surnameVal.isEmpty) {
      surnameVal = occ.surnameNow;
    }
    spVal = n.aux[_draftInputKey('spName')] ?? n.aux['spName'] ?? '';
    listVal = n.aux[_draftInputKey(n.step)] ?? '';

    // فامیلی برای نسل‌های قدیمی اجباری نیست — در صورت نیاز رد می‌شود
    if (n.step == 'surname') {
      final oldGen = n.depth >= 5;
      final hasTreeSurname = occ?.surnameNow.isNotEmpty ?? false;
      if (oldGen && !hasTreeSurname) {
        // بدون پرسش رد شود
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && node?.step == 'surname') _surnameSkip();
        });
        return;
      }
    }

    // مقداردهی اولیهٔ فهرست‌ها از شجره
    if (n.step == 'siblings' || n.step == 'childrenList') {
      if (n.aux['init'] != '1') {
        _initList(n);
      } else {
        _filterList(n);
      }
    }
  }

  void _filterList(TNode n) {
    final currentScope = scope;
    if (currentScope == null) return;
    final isChildren = n.step == 'childrenList';
    final allowed = currentScope.canAddFromList(n);
    n.entries.removeWhere((entry) {
      final id = entry['tid'] ?? '';
      if (id.isNotEmpty && !currentScope.canListEntry(n, id)) return true;
      if (id.isEmpty && !allowed) return true;
      if (id.isEmpty &&
          currentScope.degreeForTask(n) + (isChildren ? 1 : 2) > 4) {
        return true;
      }
      return false;
    });
  }

  /// والدِ موردنظر گام (برای prefill)
  Person? _parentOccupant(TNode n, String step) {
    if (step == 'spFather' || step == 'spMother') {
      final spId = n.aux['spPersonId'] ?? '';
      final sp = _byId(spId);
      if (sp == null) return null;
      return step == 'spFather'
          ? (sp.fatherId.isNotEmpty ? _byId(sp.fatherId) : null)
          : (sp.motherId.isNotEmpty ? _byId(sp.motherId) : null);
    }
    // father/mother از دید خودِ نود
    final self = _occupantOf(n) ?? _byId(n.personId);
    if (self == null) {
      // A typed draft has no stored parents. Never reuse the old occupant's
      // parents just because the slot still points at an existing record.
      if (n.name.isNotEmpty || n.aux['ignoreSlotOccupant'] == '1') return null;
      // نود هنوز اسم ندارد — والد از دید جایگاهش: anchor
      final anchor = _byId(n.slotAnchor);
      if (anchor == null) return null;
      if (step == 'father') {
        return anchor.fatherId.isNotEmpty ? _byId(anchor.fatherId) : null;
      }
      if (step == 'mother') {
        return anchor.motherId.isNotEmpty ? _byId(anchor.motherId) : null;
      }
      return null;
    }
    if (step == 'father') {
      return self.fatherId.isNotEmpty ? _byId(self.fatherId) : null;
    }
    if (step == 'mother') {
      return self.motherId.isNotEmpty ? _byId(self.motherId) : null;
    }
    return null;
  }

  void _initList(TNode n) {
    n.aux['init'] = '1';
    final person = _byId(n.personId) ?? _byId(n.slotAnchor);
    if (person == null) return;
    final isChildren = n.step == 'childrenList';
    final ids = <String>[];
    if (isChildren) {
      ids.addAll(AppData.instance.childrenIds(person.id));
    } else {
      final seen = <String>{};
      if (person.fatherId.isNotEmpty) {
        seen.addAll(AppData.instance.childrenIds(person.fatherId));
      }
      if (person.motherId.isNotEmpty) {
        seen.addAll(AppData.instance.childrenIds(person.motherId));
      }
      seen.remove(person.id);
      ids.addAll(seen);
    }
    ids.removeWhere((id) => !(scope?.canListEntry(n, id) ?? false));
    n.entries = ids
        .map((id) => _byId(id))
        .where((x) => x != null)
        .map((x) => {
              'name': x!.name,
              'tid': x.id,
              'kept': '1',
            })
        .toList();
  }

  // ── هستهٔ پیشروی ────────────────────────────────────────────────

  MatchResult _matchName(String entered) {
    final n = node!;
    final occ = _occupantOf(n);
    if (occ != null) {
      return matcher!.matchPerson(
        occupant: occ,
        entered: entered,
        field: n.slotField,
        anchor: _anchorPerson(),
      );
    }
    return matcher!.matchSlot(
      anchor: _anchorPerson(),
      field: n.slotField,
      entered: entered,
    );
  }

  void _report({
    required String kind,
    required String field,
    String treeValue = '',
    required String userValue,
    Person? person,
    List<String> notes = const [],
  }) {
    final n = node!;
    final prog = p!;
    TreeStore.enqueueReport(prog, {
      'kind': kind,
      'field': field,
      'treeValue': treeValue,
      'userValue': userValue,
      'pid': person?.id ?? '',
      'pname': person?.name ?? '',
      'personName': n.name.isNotEmpty ? n.name : n.prefill,
      'anchorId': n.slotAnchor,
      'anchorName': _anchorName(),
      'role': _roleLabel(),
      'section': n.section,
      'notes': notes,
    });
    // A confirmed discrepancy is useful to the manager immediately; do not
    // wait for the user to finish the rest of the branch.
    unawaited(TreeStore.flushReports(prog));
  }

  bool _isRootPerson(Person? occ, String name) {
    if (occ != null && matcher!.isRoot(occ)) return true;
    return matcher!.isRootName(name);
  }

  void _advance({TNode? followTask}) {
    final n = node;
    if (n == null) return;
    var allowed = scope?.permittedSteps(n) ?? TreeStore.stepsFor(n);
    if (n.kind == 'ancestry' && n.aux['nameAccepted'] == '1') {
      final parentSteps = allowed
          .where((step) => step == 'father' || step == 'mother')
          .toList();
      if (parentSteps.isNotEmpty) allowed = parentSteps;
    }
    final current = allowed.indexOf(n.step);
    if (current < 0 || current + 1 >= allowed.length) {
      if (followTask == null) {
        _finishNode();
        return;
      }
      // The current branch has no remaining prompts. Keep it suspended until
      // the newly confirmed ancestor line has been explored.
      n.step = '__pending_finish__';
    } else {
      n.step = allowed[current + 1];
    }
    if (followTask != null) {
      followTask.aux['resumeNodeId'] = n.id;
      activeNodeId = followTask.id;
    }
    _bindNode();
    _save();
  }

  void _finishNode() {
    final n = node;
    final prog = p;
    if (n == null || prog == null) return;
    final resumeId = n.aux.remove('resumeNodeId');
    n.done = true;
    n.deferred = false;
    n.step = '__done__';
    unawaited(TreeStore.flushReports(prog));

    if (resumeId != null) {
      TNode? resume;
      for (final candidate in prog.queue) {
        if (candidate.id == resumeId &&
            !candidate.done &&
            !candidate.deferred) {
          resume = candidate;
          break;
        }
      }
      if (resume != null && (scope?.canInterview(resume) ?? true)) {
        activeNodeId = resume.id;
        setState(_bindNode);
        unawaited(TreeStore.save());
        return;
      }
    }

    // Chart-launched interviews return to the chart only after the entire
    // nested parent line (and its suspended caller) is complete.
    if (widget.returnToChart) {
      unawaited(TreeStore.save());
      Navigator.of(context).pop();
      return;
    }

    activeNodeId = null;
    if (prog.firstOpenInSection(activeSection) == null) {
      unawaited(TreeStore.save());
      final deferred = prog.deferredCount(activeSection);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(deferred > 0
            ? trf('{0}: {1} شاخه برای ادامهٔ بعد نگه داشته شده است.', [TreeProgress.sectionTitle(activeSection), deferred])
            : trf('{0} تکمیل شد ✓', [TreeProgress.sectionTitle(activeSection)])),
        backgroundColor: deferred > 0 ? Brand.gold : brandGreen,
        behavior: SnackBarBehavior.floating,
      ));
      Navigator.of(context).pop();
      return;
    }
    setState(_bindNode);
    unawaited(TreeStore.save());
  }

  String _draftInputKey(String step) => 'draftInput_$step';

  void _capturePendingInput(TNode n) {
    String? value;
    switch (n.step) {
      case 'name':
        if (!nameShowTree) value = nameVal;
        break;
      case 'father':
      case 'mother':
      case 'spFather':
      case 'spMother':
        value = parentVal;
        break;
      case 'spName':
        value = spVal;
        break;
      case 'surname':
      case 'spSurname':
        value = surnameVal;
        break;
      case 'siblings':
      case 'childrenList':
        value = listVal;
        break;
    }
    if (value != null) n.aux[_draftInputKey(n.step)] = value;
  }

  void _draftInputChanged(String step, String value) {
    final current = node;
    if (current == null || current.step != step) return;
    switch (step) {
      case 'name':
        nameVal = value;
        break;
      case 'father':
      case 'mother':
      case 'spFather':
      case 'spMother':
        parentVal = value;
        break;
      case 'spName':
        spVal = value;
        break;
      case 'surname':
      case 'spSurname':
        surnameVal = value;
        break;
      case 'siblings':
      case 'childrenList':
        listVal = value;
        break;
      default:
        return;
    }
    current.aux[_draftInputKey(step)] = value;
    // Save every edit, not only the completed answer. A force-close or a
    // process restart while the user is typing must resume this same prompt.
    unawaited(TreeStore.save().catchError((Object _) {}));
  }

  void _persistCurrentInput() {
    if (p == null) return;
    final current = node;
    if (current != null) _capturePendingInput(current);
    unawaited(TreeStore.save().catchError((Object _) {}));
  }

  Future<void> _returnToPreviousPage() async {
    if (_returningToPreviousPage) return;
    _returningToPreviousPage = true;
    final current = node;
    if (current != null) _capturePendingInput(current);
    try {
      await TreeStore.save();
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        // Chart-launched interviews return to the chart; ordinary interviews
        // return to their section page. Neither path jumps to a main menu.
        navigator.pop();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
        content: Text(tr('صفحهٔ قبلی در این جریان در دسترس نیست.')),
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      _returningToPreviousPage = false;
    }
  }

  void _deferCurrentBranch() {
    final current = node;
    final prog = p;
    if (current == null || prog == null) return;

    _capturePendingInput(current);
    TreeStore.pushUndo(prog);
    TreeStore.defer(current);
    activeNodeId = null;

    TNode? next;
    for (final candidate in prog.queue) {
      if (candidate.section == activeSection &&
          !candidate.done &&
          !candidate.deferred &&
          (scope?.canInterview(candidate) ?? true)) {
        next = candidate;
        break;
      }
    }
    if (next != null) {
      activeNodeId = next.id;
      setState(_bindNode);
      unawaited(TreeStore.save());
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            trf('این شاخه برای بعد نگه داشته شد؛ «{0}» را ادامه می‌دهیم.', [_taskDisplayName(next)])),
        backgroundColor: brandGreen,
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    unawaited(TreeStore.save());
    if (widget.returnToChart) {
      Navigator.of(context).pop();
      return;
    }
    setState(_bindNode);
  }

  void _resumeDeferredBranch() {
    final prog = p;
    if (prog == null) return;
    final deferred = prog.firstDeferredInSection(activeSection);
    if (deferred == null) return;
    TreeStore.pushUndo(prog);
    TreeStore.resume(deferred);
    activeNodeId = deferred.id;
    setState(_bindNode);
    unawaited(TreeStore.save());
  }

  String _taskDisplayName(TNode task) {
    if (task.name.isNotEmpty) return task.name;
    if (task.prefill.isNotEmpty) return task.prefill;
    return switch (task.slotField) {
      'f' => tr('پدر'),
      'm' => tr('مادر'),
      'pid' => tr('همسر'),
      'child' => tr('فرزند'),
      'sib' => tr('خواهر یا برادر'),
      _ => tr('شاخهٔ بعدی'),
    };
  }

  void _save() {
    TreeStore.save();
    if (mounted) setState(() {});
  }

  bool _back() {
    final prog = p;
    if (prog == null) return false;
    final ok = TreeStore.popUndo(prog);
    if (ok) {
      TreeStore.save();
      setState(_bindNode);
    }
    return ok;
  }

  // ── پاسخ‌گویی به گام‌ها ─────────────────────────────────────────

  void _answerAlive(int v) {
    final n = node!;
    TreeStore.pushUndo(p!);
    final occ = _occupantOf(n);
    if (occ != null) {
      final notes = matcher!.aliveNotes(occ, v == 1);
      if (notes.isNotEmpty) {
        _report(
          kind: 'mismatch',
          field: 'alive',
          treeValue: occ.deceased ? tr('فوت‌شده') : tr('زنده'),
          userValue: v == 1 ? tr('زنده') : tr('فوت‌شده'),
          person: occ,
          notes: notes,
        );
      }
    }
    n.alive = v;
    _advance();
  }

  void _answerMarital(int v) {
    final n = node!;
    TreeStore.pushUndo(p!);
    n.marital = v;
    if (v == 0) {
      // مجرد — همسر و فرزندی در کار نیست؛ شاخه بسته می‌شود
      _finishNode();
      return;
    }
    _advance();
  }

  void _answerTribe(int v) {
    final n = node!;
    TreeStore.pushUndo(p!);
    n.tribe = v;
    _advance();
  }

  void _nameConfirm() {
    final n = node!;
    final occ = _occupantOf(n);
    if (occ == null) return;
    TreeStore.pushUndo(p!);
    n.name = occ.name;
    n.personId = occ.id;
    n.aux.remove(_draftInputKey('name'));
    n.aux.remove('rejectedTreePersonId');
    if (_isRootPerson(occ, occ.name)) {
      n.alive = 0; // ریشه — فوت‌شده؛ «بیشتر از اونو نداریم»
      _finishNode();
      return;
    }
    _advance();
  }

  void _nameReject() {
    final n = node;
    if (n == null) return;
    final occupant = _occupantOf(n);
    TreeStore.pushUndo(p!);
    if (occupant != null) n.aux['rejectedTreePersonId'] = occupant.id;
    n.prefill = '';
    n.aux.remove(_draftInputKey('name'));
    setState(() {
      nameShowTree = false;
      nameVal = '';
      err = '';
    });
  }

  Future<void> _nameNext() async {
    final n = node;
    if (n == null) return;
    final entered = nameVal.trim();
    if (entered.isEmpty) {
      setState(() => err = _nameNeedsCorrection(n)
          ? trf('نام درستِ {0} را وارد کنید تا به مرحلهٔ بعد بروید.', [_roleLabel()])
          : tr('نام را بنویسید، از شجره تأیید کنید یا شاخه را برای بعد نگه دارید'));
      return;
    }
    final m = _matchName(entered);
    final rejectedId = n.aux['rejectedTreePersonId'] ?? '';
    final rejectedSame = m.kind == 'confirmed' &&
        rejectedId.isNotEmpty &&
        rejectedId == m.occupantId;
    final candidateIds = <String>{...m.candidateIds};
    if (m.kind == 'confirmed') {
      candidateIds.addAll(
        matcher!
            .similarCandidates(
              entered,
              anchor: _anchorPerson(),
              field: n.slotField,
            )
            .map((person) => person.id),
      );
    }
    if ((rejectedSame || m.kind == 'confirmed') &&
        (m.occupantId ?? '').isNotEmpty) {
      candidateIds.add(m.occupantId!);
    }
    final matchForDialog = MatchResult(
      kind: m.kind,
      confidence: m.confidence,
      occupantId: m.occupantId,
      occupantName: m.occupantName,
      notes: m.notes,
      candidateIds: candidateIds.toList(),
    );
    Person? chosen;
    var rejectedRecordedPerson = rejectedSame;
    if (matchForDialog.candidateIds.isNotEmpty) {
      final choice = await _askSimilarCandidate(
        match: matchForDialog,
        entered: entered,
        field: n.slotField,
        anchor: _anchorPerson(),
      );
      if (!mounted || choice == null) return;
      if (!choice.continueWithTypedName) {
        chosen = choice.person;
        if (chosen == null) return;
      } else if (m.kind == 'confirmed' && !rejectedSame) {
        rejectedRecordedPerson = true;
      }
    }

    TreeStore.pushUndo(p!);
    n.aux.remove(_draftInputKey('name'));
    final selectedDifferentPerson = m.kind == 'confirmed' &&
        (m.occupantId ?? '').isNotEmpty &&
        chosen != null &&
        chosen.id != m.occupantId;
    if (chosen != null &&
        !(m.kind == 'confirmed' &&
            !rejectedSame &&
            chosen.id == m.occupantId)) {
      final treePerson = _byId(m.occupantId ?? '');
      final isMismatch = m.kind == 'mismatch' ||
          rejectedRecordedPerson ||
          selectedDifferentPerson;
      _report(
        kind: isMismatch ? 'mismatch' : 'newname',
        field: n.slotField,
        treeValue: isMismatch ? m.occupantName : '',
        userValue: chosen.name,
        person: treePerson ?? chosen,
        notes: <String>[
          ...m.notes,
          'کاربر فرد «${_identityLabel(chosen)}» را برای جایگاه '
              '«${_roleLabel()}» تأیید کرد؛ پیوند برای بررسی مدیر است.',
          if (selectedDifferentPerson)
            tr('فرد انتخاب‌شده با شخص ثبت‌شده در همین جایگاه متفاوت است.'),
        ],
      );
    } else if (chosen == null) {
      if (m.kind == 'mismatch' || rejectedRecordedPerson) {
        _report(
          kind: 'mismatch',
          field: n.slotField,
          treeValue: m.occupantName,
          userValue: entered,
          person: _byId(m.occupantId ?? ''),
          notes: <String>[
            ...m.notes,
            if (rejectedRecordedPerson)
              tr('کاربر پس از دیدن مشخصات هویتی، این فرد ثبت‌شده را رد کرد.'),
          ],
        );
      } else if (m.kind == 'newname') {
        _report(
          kind: 'newname',
          field: n.slotField,
          treeValue: '',
          userValue: entered,
          notes: m.notes,
        );
      }
    }
    if (chosen != null) {
      n.name = chosen.name;
      n.personId = chosen.id;
      n.aux.remove('ignoreSlotOccupant');
    } else {
      n.name = entered;
      if (rejectedRecordedPerson && n.kind != 'chartperson') {
        n.personId = '';
        n.aux['ignoreSlotOccupant'] = '1';
      } else if (m.kind == 'confirmed' &&
          !rejectedRecordedPerson &&
          (m.occupantId ?? '').isNotEmpty) {
        n.personId = m.occupantId ?? '';
        n.aux.remove('ignoreSlotOccupant');
      } else if (n.personId.isEmpty) {
        n.aux['ignoreSlotOccupant'] = '1';
      }
    }
    n.aux.remove('rejectedTreePersonId');

    final selectedPerson = chosen ??
        (n.personId.isNotEmpty ? _byId(n.personId) : null) ??
        (!rejectedRecordedPerson && m.kind == 'confirmed'
            ? _byId(m.occupantId ?? '')
            : null);
    if (_isRootPerson(selectedPerson, n.name)) {
      n.alive = 0;
      _finishNode();
      return;
    }
    _advance();
  }

  void _parentConfirm() {
    final n = node!;
    final target = _parentOccupant(n, n.step);
    if (target == null) return;
    TreeStore.pushUndo(p!);
    n.aux.remove(_draftInputKey(n.step));
    n.aux.remove('rejected_${n.step}');
    if (_isRootPerson(target, target.name)) {
      _advance();
      return;
    }
    final child = _spawnParent(n, n.step, target.name, target.id);
    if (child == null) {
      _advance();
    } else {
      _advance(followTask: child);
    }
  }

  void _parentReject() {
    final n = node;
    if (n == null) return;
    final target = _parentOccupant(n, n.step);
    TreeStore.pushUndo(p!);
    if (target != null) n.aux['rejected_${n.step}'] = target.id;
    n.aux.remove(_draftInputKey(n.step));
    setState(() {
      parentShowTree = false;
      parentVal = '';
      err = '';
    });
  }

  void _parentUnknown() {
    // Keep the current person and all answers at this exact step for later.
    _deferCurrentBranch();
  }

  void _nameUnknown() {
    // A missing name is not a completed/unknown record: set this draft aside.
    _deferCurrentBranch();
  }

  Future<void> _parentNext() async {
    final n = node;
    if (n == null) return;
    final entered = parentVal.trim();
    if (entered.isEmpty) {
      setState(() => err = _parentNeedsCorrection(n)
          ? tr('نام درست را وارد کنید تا به مرحلهٔ بعد بروید.')
          : tr('نام را بنویسید یا «نمی‌دانم — برای بعد نگه دار» بزنید'));
      return;
    }
    Person? anchorForMatch;
    String fieldForMatch;
    if (n.step == 'spFather' || n.step == 'spMother') {
      anchorForMatch = _byId(n.aux['spPersonId'] ?? '');
      fieldForMatch = n.step == 'spFather' ? 'f' : 'm';
    } else {
      anchorForMatch = n.aux['ignoreSlotOccupant'] == '1' && n.personId.isEmpty
          ? null
          : _occupantOf(n) ?? _byId(n.personId) ?? _anchorPerson();
      fieldForMatch = n.step == 'father' ? 'f' : 'm';
    }
    final m = matcher!.matchSlot(
      anchor: anchorForMatch,
      field: fieldForMatch,
      entered: entered,
    );
    final rejectedKey = 'rejected_${n.step}';
    final rejectedId = n.aux[rejectedKey] ?? '';
    final rejectedSame = m.kind == 'confirmed' &&
        rejectedId.isNotEmpty &&
        rejectedId == m.occupantId;
    var matchForDialog = m;
    if (rejectedSame) {
      final candidates = matcher!
          .similarCandidates(
            entered,
            anchor: anchorForMatch,
            field: fieldForMatch,
          )
          .map((person) => person.id)
          .toSet()
        ..add(m.occupantId!);
      matchForDialog = MatchResult(
        kind: m.kind,
        confidence: m.confidence,
        occupantId: m.occupantId,
        occupantName: m.occupantName,
        notes: m.notes,
        candidateIds: candidates.toList(),
      );
    }
    Person? chosen;
    if (matchForDialog.candidateIds.isNotEmpty) {
      final choice = await _askSimilarCandidate(
        match: matchForDialog,
        entered: entered,
        field: fieldForMatch,
        anchor: anchorForMatch,
      );
      if (!mounted || choice == null) return;
      if (!choice.continueWithTypedName) {
        chosen = choice.person;
        if (chosen == null) return;
      }
    }

    final confirmedName = chosen?.name ?? entered;
    final personId = chosen?.id ??
        (m.kind == 'confirmed' && !rejectedSame ? (m.occupantId ?? '') : '');
    TreeStore.pushUndo(p!);
    n.aux.remove(_draftInputKey(n.step));
    if (chosen != null) {
      _report(
        kind: m.kind == 'mismatch' || rejectedSame ? 'mismatch' : 'newname',
        field: fieldForMatch,
        treeValue: m.kind == 'mismatch' || rejectedSame ? m.occupantName : '',
        userValue: chosen.name,
        person: _byId(m.occupantId ?? '') ?? chosen,
        notes: <String>[
          ...m.notes,
          'کاربر «${_identityLabel(chosen)}» را برای «${_roleForField(fieldForMatch, anchorForMatch)}» '
              'انتخاب کرد؛ این پیوند برای بررسی مدیر است.',
        ],
      );
    } else if (chosen == null && (m.kind == 'mismatch' || rejectedSame)) {
      _report(
        kind: 'mismatch',
        field: fieldForMatch,
        treeValue: m.occupantName,
        userValue: entered,
        person: _byId(m.occupantId ?? ''),
        notes: <String>[
          ...m.notes,
          if (rejectedSame)
            tr('کاربر پس از دیدن مشخصات هویتی، این فرد ثبت‌شده را رد کرد.'),
        ],
      );
    } else if (chosen == null && m.kind == 'newname') {
      _report(
        kind: 'newname',
        field: fieldForMatch,
        treeValue: '',
        userValue: entered,
        notes: m.notes,
      );
    }
    n.aux.remove(rejectedKey);

    if (_isRootPerson(
        chosen ?? (personId.isEmpty ? null : _byId(personId)), confirmedName)) {
      _advance();
      return;
    }
    final child = _spawnParent(n, n.step, confirmedName, personId);
    if (child == null) {
      _advance();
    } else {
      _advance(followTask: child);
    }
  }

  TNode? _spawnParent(TNode n, String step, String name, String personId) {
    final knownPerson = personId.isEmpty ? null : _byId(personId);
    if (matcher!.isRootName(name) ||
        (knownPerson != null && matcher!.isRoot(knownPerson))) {
      return null;
    }
    final isSp = step == 'spFather' || step == 'spMother';
    final field = (step == 'father' || step == 'spFather') ? 'f' : 'm';
    final currentDegree = scope?.degreeForTask(n) ?? n.depth;
    final spouseId = n.aux['spPersonId'] ?? '';
    final anchorId = isSp
        ? (spouseId.isNotEmpty ? spouseId : 'draft-spouse:${n.id}')
        : (n.personId.isNotEmpty ? n.personId : 'draft:${n.id}');

    for (final queued in p!.queue) {
      if (queued.done ||
          queued.kind != 'ancestry' ||
          queued.slotAnchor != anchorId ||
          queued.slotField != field) {
        continue;
      }
      final samePerson = personId.isNotEmpty
          ? queued.personId == personId
          : queued.personId.isEmpty &&
              (queued.name == name || queued.prefill == name);
      if (!samePerson) continue;
      queued.personId = personId;
      queued.prefill = name;
      queued.name = name;
      if (personId.isEmpty) {
        queued.aux['ignoreSlotOccupant'] = '1';
      } else {
        queued.aux.remove('ignoreSlotOccupant');
      }
      final allowed =
          scope?.permittedSteps(queued) ?? TreeStore.stepsFor(queued);
      final nameIndex = allowed.indexOf('name');
      if (nameIndex >= 0 && nameIndex + 1 < allowed.length) {
        queued.step = allowed[nameIndex + 1];
      }
      return queued;
    }

    final child = TreeStore.newNode(
      kind: 'ancestry',
      section: n.section,
      slotAnchor: anchorId,
      slotField: field,
      personId: personId,
      prefill: name,
      depth: n.depth + 1,
    );
    child.name = name;
    child.aux['nameAccepted'] = '1';
    if (personId.isEmpty) child.aux['ignoreSlotOccupant'] = '1';
    child.aux['scopeDegree'] = '${currentDegree + (isSp ? 2 : 1)}';
    if (!isSp &&
        (step == 'father' || step == 'mother') &&
        (scope?.taskOnDirectAncestorLine(n) ?? false)) {
      child.aux['ancestorLine'] = '1';
    }
    // The parent name was just confirmed/entered. Start with that person's
    // own parents so the same family line is followed without an unrelated
    // detour through life/surname questions.
    final allowed = scope?.permittedSteps(child) ?? TreeStore.stepsFor(child);
    final nameIndex = allowed.indexOf('name');
    if (nameIndex >= 0 && nameIndex + 1 < allowed.length) {
      child.step = allowed[nameIndex + 1];
    } else if (allowed.isNotEmpty && allowed.first != 'name') {
      child.step = allowed.first;
    }
    // Depth-first: immediately follow the newly confirmed parent's branch.
    p!.queue.insert(0, child);
    return child;
  }

  void _surnameNext() {
    final n = node!;
    final entered = surnameVal.trim();
    final occ = _occupantOf(n);
    if (occ == null && entered.isEmpty) {
      setState(() => err = tr('فامیلی را بنویسید یا «نداشت» بزنید'));
      return;
    }
    TreeStore.pushUndo(p!);
    n.aux.remove(_draftInputKey(n.step));
    if (occ != null && occ.surnameNow.isNotEmpty) {
      final same =
          nameSimilarity(entered, occ.surnameNow) >= 0.8 || entered.isEmpty;
      if (!same) {
        _report(
          kind: 'mismatch',
          field: 'surname',
          treeValue: occ.surnameNow,
          userValue: entered,
          person: occ,
          notes: [tr('فامیلی ثبت‌شده در شجره با فامیلی کاربر یکی نیست')],
        );
      }
      n.surname = entered.isEmpty ? occ.surnameNow : entered;
    } else {
      n.surname = entered;
    }
    _advance();
  }

  void _surnameSkip() {
    final n = node;
    if (n == null) return;
    final occ = _occupantOf(n);
    TreeStore.pushUndo(p!);
    n.aux.remove(_draftInputKey(n.step));
    if (occ != null && occ.surnameNow.isNotEmpty) {
      n.surname = occ.surnameNow; // همان فامیلیِ شجره نگه داشته می‌شود
    } else {
      n.surnameSkip = 1; // نداشت — نسل قدیمی
    }
    _advance();
  }

  Future<void> _spouseNameNext() async {
    final n = node;
    if (n == null) return;
    final entered = spVal.trim();
    if (entered.isEmpty) {
      setState(() => err = tr('لطفاً نام همسر را بنویسید'));
      return;
    }
    final anchor = _byId(n.personId) ?? _occupantOf(n) ?? _anchorPerson();
    final match =
        matcher!.matchSlot(anchor: anchor, field: 'pid', entered: entered);
    final candidateIds = <String>{...match.candidateIds};
    if (match.kind == 'confirmed') {
      candidateIds.addAll(
        matcher!
            .similarCandidates(entered, anchor: anchor, field: 'pid')
            .map((person) => person.id),
      );
    }
    if ((match.occupantId ?? '').isNotEmpty) {
      candidateIds.add(match.occupantId!);
    }
    final matchForDialog = MatchResult(
      kind: match.kind,
      confidence: match.confidence,
      occupantId: match.occupantId,
      occupantName: match.occupantName,
      notes: match.notes,
      candidateIds: candidateIds.toList(),
    );
    Person? chosen;
    var rejectedRecordedPerson = false;
    if (matchForDialog.candidateIds.isNotEmpty) {
      final choice = await _askSimilarCandidate(
        match: matchForDialog,
        entered: entered,
        field: 'pid',
        anchor: anchor,
      );
      if (!mounted || choice == null) return;
      if (!choice.continueWithTypedName) {
        chosen = choice.person;
        if (chosen == null) return;
      } else if (match.kind == 'confirmed' &&
          (match.occupantId ?? '').isNotEmpty) {
        // "None" is an explicit rejection, not an implicit acceptance of the
        // currently recorded spouse.
        rejectedRecordedPerson = true;
      }
    }

    TreeStore.pushUndo(p!);
    n.aux.remove(_draftInputKey('spName'));
    final selectedDifferentPerson = match.kind == 'confirmed' &&
        (match.occupantId ?? '').isNotEmpty &&
        chosen != null &&
        chosen.id != match.occupantId;
    if (chosen != null &&
        !(match.kind == 'confirmed' && chosen.id == match.occupantId)) {
      _report(
        kind: match.kind == 'mismatch' || selectedDifferentPerson
            ? 'mismatch'
            : 'newname',
        field: 'pid',
        treeValue: match.kind == 'mismatch' || selectedDifferentPerson
            ? match.occupantName
            : '',
        userValue: chosen.name,
        person: _byId(match.occupantId ?? '') ?? chosen,
        notes: <String>[
          ...match.notes,
          'کاربر «${_identityLabel(chosen)}» را همسرِ ${_personName()} ' +
              tr('انتخاب کرد؛ پیوند برای بررسی مدیر است.'),
          if (selectedDifferentPerson)
            tr('فرد انتخاب‌شده با همسر ثبت‌شده در شجره متفاوت است.'),
        ],
      );
    } else if (match.kind == 'mismatch' || rejectedRecordedPerson) {
      _report(
        kind: 'mismatch',
        field: 'pid',
        treeValue: match.occupantName,
        userValue: entered,
        person: _byId(match.occupantId ?? ''),
        notes: <String>[
          ...match.notes,
          if (rejectedRecordedPerson)
            tr('کاربر پس از دیدن مشخصات هویتی، همسر ثبت‌شده را رد کرد.'),
        ],
      );
    } else if (match.kind == 'newname') {
      _report(
        kind: 'newname',
        field: 'pid',
        treeValue: '',
        userValue: entered,
        notes: match.notes,
      );
    }
    n.aux['spName'] = chosen?.name ?? entered;
    n.aux['spPersonId'] = chosen?.id ??
        (match.kind == 'confirmed' && !rejectedRecordedPerson
            ? (match.occupantId ?? '')
            : '');
    _advance();
  }

  // ── فهرست‌ها ────────────────────────────────────────────────────

  void _listAdd() {
    final n = node!;
    if (!(scope?.canAddFromList(n) ?? false)) {
      setState(() => err = tr('افزودن این شاخه بیرون از محدودهٔ مجاز است'));
      return;
    }
    final v = listVal.trim();
    if (v.isEmpty) {
      setState(() => err = tr('نام را بنویسید'));
      return;
    }
    if (n.entries.any((e) => e['name'] == v)) {
      setState(() => err = tr('این نام قبلاً اضافه شده است'));
      return;
    }
    TreeStore.pushUndo(p!);
    n.aux.remove(_draftInputKey(n.step));
    n.entries.add({'name': v, 'tid': '', 'kept': '1'});
    setState(() {
      listVal = '';
      err = '';
    });
    TreeStore.save();
  }

  void _listToggle(int i) {
    final n = node!;
    TreeStore.pushUndo(p!);
    final e = n.entries[i];
    e['kept'] = e['kept'] == '1' ? '0' : '1';
    setState(() {});
    TreeStore.save();
  }

  void _listRemoveAt(int i) {
    final n = node!;
    TreeStore.pushUndo(p!);
    n.entries.removeAt(i);
    setState(() {});
    TreeStore.save();
  }

  void _listClose() {
    final n = node!;
    TreeStore.pushUndo(p!);
    n.aux.remove(_draftInputKey(n.step));
    final isChildren = n.step == 'childrenList';

    // حذف‌های انجام‌شده روی افراد شجره → گزارش مغایرت
    for (final e in n.entries) {
      final tid = e['tid'] ?? '';
      if (tid.isNotEmpty && e['kept'] != '1') {
        _report(
          kind: 'mismatch',
          field: isChildren ? 'children' : 'siblings',
          treeValue: e['name'] ?? '',
          userValue: tr('حذف شد'),
          person: _byId(tid),
          notes: const ['کاربر این فرد را از فهرست حذف کرد'],
        );
      }
    }

    // ساخت شاخه برای هر فردِ نگه‌داشته‌شده (ترتیب از اول)
    final kept = n.entries.where((e) => e['kept'] == '1').toList();
    final anchorId = n.personId.isNotEmpty
        ? n.personId
        : (n.aux['anchorDraftId'] ?? n.slotAnchor);
    final anchorDepth = scope?.degreeForTask(n) ?? n.depth;
    for (var i = kept.length - 1; i >= 0; i--) {
      final e = kept[i];
      final name = e['name'] ?? '';
      final tid = e['tid'] ?? '';
      if (name.isEmpty) continue;
      if (tid.isNotEmpty && !(scope?.canSee(tid) ?? false)) continue;
      final degree = anchorDepth + (isChildren ? 1 : 2);
      if (degree > 4) continue;
      final targetKind = isChildren ? 'child' : 'sibling';
      final alreadyQueued = p!.queue.any((candidate) =>
          candidate.kind == targetKind &&
          candidate.slotAnchor == anchorId &&
          (tid.isNotEmpty
              ? candidate.personId == tid
              : candidate.personId.isEmpty &&
                  (candidate.name == name || candidate.prefill == name)));
      if (alreadyQueued) continue;
      final depth = isChildren ? n.depth + 1 : n.depth;
      final child = TreeStore.newNode(
        kind: isChildren ? 'child' : 'sibling',
        section: n.section,
        slotAnchor: anchorId,
        slotField: isChildren ? 'child' : 'sib',
        personId: tid,
        prefill: name,
        depth: depth,
      );
      child.aux['scopeDegree'] = '$degree';
      p!.queue.insert(0, child);
    }
    _advance();
  }

  // ── رابط گام‌ها ─────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final prog = p;
    final n = node;
    if (prog == null) {
      return const Scaffold(
        backgroundColor: brandBg,
        body: Center(child: CircularProgressIndicator(color: brandGreen)),
      );
    }
    if (n == null || privacyBlocked) {
      final deferred = prog.firstDeferredInSection(activeSection);
      return Scaffold(
        backgroundColor: brandBg,
        appBar: AppBar(
          backgroundColor: brandInk,
          foregroundColor: brandInkOn,
          title:       Text(tr('مصاحبهٔ شجره‌نامه')),
          leading: IconButton(
            icon: const Icon(Icons.arrow_forward),
            tooltip: widget.returnToChart
                ? tr('بازگشت به نمودار')
                : tr('بازگشت به شجره‌نامه'),
            onPressed: _returnToPreviousPage,
          ),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    privacyBlocked
                        ? Icons.lock_outline
                        : deferred != null
                            ? Icons.pause_circle_outline_rounded
                            : Icons.task_alt,
                    size: 46,
                    color: privacyBlocked
                        ? brandGold
                        : deferred != null
                            ? brandGold
                            : brandGreen,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    privacyBlocked
                        ? tr('این شاخه خارج از محدودهٔ مجاز است؛ جزئیات آن نمایش یا ویرایش نمی‌شود.')
                        : deferred != null
                            ? tr('شاخهٔ فعال دیگری در این بخش باقی نمانده است.')
                            : tr('در این بخش شاخهٔ بازی برای پاسخ‌گویی وجود ندارد.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: brandInk, height: 1.7),
                  ),
                  if (!privacyBlocked && deferred != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      trf('{0} شاخه بدون حذفِ پیش‌نویس برای ادامه نگه داشته شده است.', [prog.deferredCount(activeSection)]),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: brandInkSub, height: 1.7, fontSize: 13),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: _resumeDeferredBranch,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(trf('ادامهٔ {0}', [_taskDisplayName(deferred)])),
                      style: FilledButton.styleFrom(
                        backgroundColor: brandGreen,
                        foregroundColor: brandInkOn,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _returnToPreviousPage,
                    child:       Text(tr('بازگشت')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final openInSec = prog.openCount(activeSection);
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandInk,
        foregroundColor: brandInkOn,
        title: Text(
          trf('{0}  •  {1} شاخه باز', [TreeProgress.sectionTitle(activeSection), openInSec]),
          style: const TextStyle(fontSize: 15),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward),
          tooltip:
              widget.returnToChart ? tr('بازگشت به نمودار') : tr('بازگشت به شجره‌نامه'),
          onPressed: _returnToPreviousPage,
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: _stepBody(n),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) {
    return Card(
      color: brandInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  Widget _errLine() => err.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(err,
              style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 13)),
        );

  /// ورودی با مقدار اولیهٔ پایدار — کلید فقط بر اساس نود و گام
  /// (تایپ کاربر کلید را عوض نمی‌کند)
  Widget _inputVal(String initial, void Function(String) onChanged,
      {String? hint, bool error = false, Key? key}) {
    return TextFormField(
      key: key ?? ValueKey('${node?.id}-${node?.step}'),
      initialValue: initial,
      textDirection: TextDirection.rtl,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hint ?? '...',
        hintStyle: const TextStyle(color: brandInkSub),
        filled: true,
        fillColor: brandInkSub.withOpacity(.1),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: error
              ? const BorderSide(color: Color(0xFFFF8A80), width: 1.4)
              : BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: brandGreen, width: 1.4),
        ),
      ),
      style: const TextStyle(color: brandInkOn, fontSize: 16),
    );
  }

  Widget _nextBtn(VoidCallback onPressed, {String? label}) {
    return FilledButton(
      style: FilledButton.styleFrom(
          backgroundColor: brandGreen,
          foregroundColor: brandInkOn,
          padding: const EdgeInsets.symmetric(vertical: 14)),
      onPressed: onPressed,
      child: Text(label ?? tr('بعد'), style: const TextStyle(fontSize: 16)),
    );
  }

  Widget _ghostBtn(String label, VoidCallback onPressed) {
    return TextButton(
      style: TextButton.styleFrom(foregroundColor: brandInkSub),
      onPressed: onPressed,
      child: Text(label),
    );
  }

  Widget _chips({
    required int current,
    required VoidCallback onYes,
    required VoidCallback onNo,
    required String yes,
    required String no,
  }) {
    return Row(
      children: [
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  current == 1 ? brandGreen : brandInkSub.withOpacity(.15),
              foregroundColor: current == 1 ? brandInkOn : brandInkOn,
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            onPressed: onYes,
            child: Text(yes,
                style: TextStyle(
                    fontWeight: current == 1 ? FontWeight.bold : null)),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: current == 0
                  ? Color(0xFFB33A3A)
                  : brandInkSub.withOpacity(.15),
              foregroundColor: brandInkOn,
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            onPressed: onNo,
            child: Text(no,
                style: TextStyle(
                    fontWeight: current == 0 ? FontWeight.bold : null)),
          ),
        ),
      ],
    );
  }

  Widget _stepBody(TNode n) {
    switch (n.step) {
      case 'marital':
        return _card([
                Text(tr('وضعیت تأهل'),
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: brandInkOn,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(_personName(),
              textAlign: TextAlign.center,
              style: const TextStyle(color: brandInkSub, fontSize: 14)),
          const SizedBox(height: 10),
          _lineagePanel(n),
          const SizedBox(height: 16),
          _chips(
            current: n.marital,
            yes: tr('متاهل'),
            no: tr('مجرد'),
            onYes: () => _answerMarital(1),
            onNo: () => _answerMarital(0),
          ),
          const SizedBox(height: 8),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'name':
        return _card([
          Text(trf('نام {0}', [_roleLabel()]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          if (!nameShowTree) ...[
            _lineagePanel(n),
            const SizedBox(height: 14),
          ],
          if (nameShowTree) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: brandGold.withOpacity(.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: brandGold),
              ),
              child: Column(
                children: [
                        Text(tr('در شجره‌نامه ثبت شده:'),
                      style: TextStyle(color: brandInkSub, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(_identityLabel(_occupantOf(n)!),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: brandInkOn,
                          fontSize: 19,
                          fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            _familyDetailsPanel(_occupantOf(n)!),
            const SizedBox(height: 8),
            Text(
              trf('نسبت با {0}: {1}', [_userName(), _kinshipToUser(_occupantOf(n)!)]),
              textAlign: TextAlign.center,
              style: const TextStyle(color: brandInkSub, fontSize: 13),
            ),
            const SizedBox(height: 4),
            Text(
              _nameConfirmationQuestion(n, _occupantOf(n)!),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 15,
                  height: 1.7,
                  fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            _lineagePanel(n),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: brandGreen,
                        foregroundColor: brandInkOn),
                    onPressed: _nameConfirm,
                    child:       Text(tr('تأیید')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: brandInkSub,
                        side: const BorderSide(color: brandInkSub)),
                    onPressed: _nameReject,
                    child:       Text(tr('رد — نام درست را می‌نویسم')),
                  ),
                ),
              ],
            ),
          ] else ...[
            if (_nameNeedsCorrection(n)) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: brandGold.withOpacity(.12),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: brandGold.withOpacity(.7)),
                ),
                child: Text(
                  trf('فرد ثبت‌شده را رد کردید. نام درستِ {0} را بنویسید؛ تغییر در دادهٔ اصلی مستقیم اعمال نمی‌شود و برای بررسی ثبت می‌شود.', [_roleLabel()]),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: brandInkOn, fontSize: 12.5, height: 1.6),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (scope?.permittedSteps(n).contains('father') == true &&
                scope?.permittedSteps(n).contains('mother') == true &&
                !_nameNeedsCorrection(n)) ...[
                    Text(
                tr('اگر این فرد در شجره پیدا نشد، نامش را وارد کنید؛ نام پدر و مادر برای تشخیص دقیق در گام‌های بعد پرسیده می‌شود.'),
                textAlign: TextAlign.center,
                style:
                    TextStyle(color: brandInkSub, fontSize: 12, height: 1.55),
              ),
              const SizedBox(height: 10),
            ],
            _inputVal(nameVal, (v) => _draftInputChanged('name', v),
                hint: tr('نام و نام خانوادگی'), error: err.isNotEmpty),
            const SizedBox(height: 12),
            _nextBtn(_nameNext),
            if (!_nameNeedsCorrection(n))
              _ghostBtn(tr('نمی‌دانم — برای بعد نگه دار'), _nameUnknown),
          ],
          if (nameShowTree)
            _ghostBtn(tr('نمی‌دانم — برای بعد نگه دار'), _nameUnknown),
          _errLine(),
          const SizedBox(height: 6),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'alive':
        return _card([
          Text(_personName(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 19,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
                Text(tr('این شخص زنده است یا فوت شده؟'),
              textAlign: TextAlign.center,
              style: TextStyle(color: brandInkSub, fontSize: 14)),
          const SizedBox(height: 10),
          _lineagePanel(n),
          const SizedBox(height: 16),
          _chips(
            current: n.alive,
            yes: tr('زنده'),
            no: tr('فوت شده'),
            onYes: () => _answerAlive(1),
            onNo: () => _answerAlive(0),
          ),
          const SizedBox(height: 8),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'surname':
        return _card([
          Text(trf('فامیلی {0}', [_personName()]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (n.depth >= 5)
                  Text(
                tr('نسل‌های قدیمی اغلب فامیلی نداشته‌اند — در صورت نداشتن رد کنید.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: brandInkSub, fontSize: 12.5)),
          const SizedBox(height: 10),
          _lineagePanel(n),
          const SizedBox(height: 12),
          if (surnameShowTree) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: brandGold.withOpacity(.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: brandGold),
              ),
              child: Column(
                children: [
                        Text(tr('در شجره‌نامه ثبت شده:'),
                      style: TextStyle(color: brandInkSub, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(surnameVal,
                      style: const TextStyle(
                          color: brandInkOn,
                          fontSize: 18,
                          fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: brandGreen,
                        foregroundColor: brandInkOn),
                    onPressed: () {
                      TreeStore.pushUndo(p!);
                      n.surname = surnameVal;
                      setState(() => surnameShowTree = false);
                      _advance();
                    },
                    child:       Text(tr('تأیید')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: brandInkSub,
                        side: const BorderSide(color: brandInkSub)),
                    onPressed: () {
                      TreeStore.pushUndo(p!);
                      setState(() {
                        surnameShowTree = false;
                        surnameVal = '';
                      });
                    },
                    child:       Text(tr('رد — اصلاح')),
                  ),
                ),
              ],
            ),
          ] else ...[
            _inputVal(surnameVal, (v) => _draftInputChanged(n.step, v),
                hint: tr('فامیلی'), error: err.isNotEmpty),
            const SizedBox(height: 12),
            _nextBtn(_surnameNext),
            _ghostBtn(
                (n.depth >= 5 || _occupantOf(n)?.surnameNow.isNotEmpty != true)
                    ? tr('نداشت — رد می‌کنم')
                    : tr('همین فامیلی شجره را نگه می‌دارم'),
                _surnameSkip),
          ],
          _errLine(),
          const SizedBox(height: 6),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'tribe':
        return _card([
          Text(trf('خانوادهٔ {0}', [_personName()]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
                Text(tr('از طایفهٔ بیگ‌زاده‌هاست؟'),
              textAlign: TextAlign.center,
              style: TextStyle(color: brandInkSub, fontSize: 14)),
          const SizedBox(height: 10),
          _lineagePanel(n),
          const SizedBox(height: 16),
          _chips(
            current: n.tribe,
            yes: tr('بله'),
            no: tr('خیر'),
            onYes: () => _answerTribe(1),
            onNo: () => _answerTribe(0),
          ),
          const SizedBox(height: 8),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'father':
      case 'mother':
      case 'spFather':
      case 'spMother':
        final who = n.step == 'father' || n.step == 'spFather' ? tr('پدر') : tr('مادر');
        final ofWhom = n.step == 'spFather' || n.step == 'spMother'
            ? (n.aux['spName']?.isNotEmpty == true ? n.aux['spName']! : tr('همسر'))
            : _personName();
        return _card([
          Text(trf('نام {0} {1}', [who, ofWhom]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          if (!parentShowTree) ...[
            _lineagePanel(n),
            const SizedBox(height: 14),
          ],
          if (parentShowTree) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: brandGold.withOpacity(.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: brandGold),
              ),
              child: Column(
                children: [
                        Text(tr('در شجره‌نامه ثبت شده:'),
                      style: TextStyle(color: brandInkSub, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(
                    _identityLabel(_parentOccupant(n, n.step)!),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: brandInkOn,
                        fontSize: 19,
                        fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
            _familyDetailsPanel(_parentOccupant(n, n.step)!),
            const SizedBox(height: 8),
            Text(
              trf('نسبت با {0}: ', [_userName()]) +
              '${_kinshipToUser(_parentOccupant(n, n.step)!)}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: brandInkSub, fontSize: 13),
            ),
            const SizedBox(height: 4),
            Text(
              trf('آیا نام {0} {1} «{2}» است؟', [who == tr('پدر') ? tr('پدرِ') : tr('مادرِ'), ofWhom, _identityLabel(_parentOccupant(n, n.step)!)]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 15,
                  height: 1.7,
                  fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            _lineagePanel(n),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: brandGreen,
                        foregroundColor: brandInkOn),
                    onPressed: _parentConfirm,
                    child:       Text(tr('تأیید')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: brandInkSub,
                        side: const BorderSide(color: brandInkSub)),
                    onPressed: _parentReject,
                    child:       Text(tr('رد — نام درست را می‌نویسم')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _ghostBtn(tr('نمی‌دانم — برای بعد نگه دار'), _parentUnknown),
          ] else ...[
            if (_parentNeedsCorrection(n)) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: brandGold.withOpacity(.12),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: brandGold.withOpacity(.7)),
                ),
                child:       Text(
                  tr('والد ثبت‌شده را رد کردید. نام درست را بنویسید؛ پاسخ به‌صورت پیش‌نویس محلی می‌ماند و دادهٔ اصلی را مستقیم تغییر نمی‌دهد.'),
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(color: brandInkOn, fontSize: 12.5, height: 1.6),
                ),
              ),
              const SizedBox(height: 10),
            ],
            _inputVal(parentVal, (v) => _draftInputChanged(n.step, v),
                hint: tr('نام و نام خانوادگی'), error: err.isNotEmpty),
            const SizedBox(height: 12),
            _nextBtn(_parentNext),
            if (!_parentNeedsCorrection(n))
              _ghostBtn(tr('نمی‌دانم — برای بعد نگه دار'), _parentUnknown),
          ],
          _errLine(),
          const SizedBox(height: 6),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'siblings':
      case 'childrenList':
        final isChildren = n.step == 'childrenList';
        final title = isChildren
            ? trf('فرزندان {0}', [_personName()])
            : trf('خواهران و برادران {0}', [_personName()]);
        return _card([
          Text(title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 17,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            isChildren
                ? tr('نام هر فرزند را اضافه کنید؛ برای هرکدام مراحل بعد پرسیده می‌شود. وقتی تمام شد «پایان فهرست» را بزنید.')
                : tr('نام هر خواهر و برادر را اضافه کنید. افرادی که در شجره هستند از قبل آمده‌اند؛ رد کردن آن‌ها به مدیر گزارش می‌شود.'),
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: brandInkSub, fontSize: 12.5, height: 1.6),
          ),
          const SizedBox(height: 10),
          _lineagePanel(n),
          const SizedBox(height: 12),
          if (n.entries.isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: n.entries.length,
                itemBuilder: (ctx, i) {
                  final e = n.entries[i];
                  final kept = e['kept'] == '1';
                  final fromTree = (e['tid'] ?? '').isNotEmpty;
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      kept ? Icons.check_circle : Icons.cancel,
                      color: kept
                          ? (fromTree ? brandGold : brandGreen)
                          : brandInkSub,
                      size: 22,
                    ),
                    title: Text(
                      e['name'] ?? '',
                      style: TextStyle(
                        color: kept ? brandInkOn : brandInkSub,
                        decoration: kept ? null : TextDecoration.lineThrough,
                        fontSize: 15,
                      ),
                    ),
                    subtitle: fromTree
                        ? Text(tr('از شجره‌نامه'),
                            style: TextStyle(
                                color: kept ? brandGold : brandInkSub,
                                fontSize: 11))
                        : null,
                    trailing: IconButton(
                      icon:
                          const Icon(Icons.close, color: brandInkSub, size: 18),
                      onPressed: () => _listRemoveAt(i),
                    ),
                    onTap: () => _listToggle(i),
                  );
                },
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _inputVal(listVal, (v) => _draftInputChanged(n.step, v),
                    hint: tr('افزودن نام…'), error: err.isNotEmpty),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _listAdd,
                icon: const Icon(Icons.add_circle, color: brandGreen, size: 38),
                tooltip: tr('افزودن'),
              ),
            ],
          ),
          _errLine(),
          const SizedBox(height: 12),
          _nextBtn(_listClose,
              label: n.entries.isEmpty
                  ? (isChildren ? tr('ندارن — پایان') : tr('ندارد — پایان'))
                  : tr('پایان فهرست و ادامه')),
          const SizedBox(height: 6),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'spName':
        return _card([
          Text(trf('نام همسر {0}', [_personName()]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          _lineagePanel(n),
          const SizedBox(height: 10),
          if (scope?.permittedSteps(n).contains('spFather') == true &&
              scope?.permittedSteps(n).contains('spMother') == true) ...[
                  Text(
              tr('اگر همسر در شجره پیدا نشد، نام او را وارد کنید؛ نام پدر و مادرش در گام‌های بعد پرسیده می‌شود.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: brandInkSub, fontSize: 12, height: 1.55),
            ),
            const SizedBox(height: 10),
          ],
          _inputVal(spVal, (v) => _draftInputChanged('spName', v),
              hint: tr('نام و نام خانوادگی همسر'), error: err.isNotEmpty),
          const SizedBox(height: 12),
          _nextBtn(_spouseNameNext),
          const SizedBox(height: 6),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'spAlive':
        return _card([
          Text(n.aux['spName'] ?? tr('همسر'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 19,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
                Text(tr('این شخص زنده است یا فوت شده؟'),
              textAlign: TextAlign.center,
              style: TextStyle(color: brandInkSub, fontSize: 14)),
          const SizedBox(height: 10),
          _lineagePanel(n),
          const SizedBox(height: 16),
          _chips(
            current: int.tryParse(n.aux['spAlive'] ?? '') ?? -1,
            yes: tr('زنده'),
            no: tr('فوت شده'),
            onYes: () {
              TreeStore.pushUndo(p!);
              final spId = n.aux['spPersonId'] ?? '';
              final occ = _byId(spId);
              if (occ != null) {
                final notes = matcher!.aliveNotes(occ, true);
                if (notes.isNotEmpty) {
                  _report(
                    kind: 'mismatch',
                    field: 'alive',
                    treeValue: occ.deceased ? tr('فوت‌شده') : tr('زنده'),
                    userValue: tr('زنده'),
                    person: occ,
                    notes: notes,
                  );
                }
              }
              n.aux['spAlive'] = '1';
              _advance();
            },
            onNo: () {
              TreeStore.pushUndo(p!);
              final spId = n.aux['spPersonId'] ?? '';
              final occ = _byId(spId);
              if (occ != null) {
                final notes = matcher!.aliveNotes(occ, false);
                if (notes.isNotEmpty) {
                  _report(
                    kind: 'mismatch',
                    field: 'alive',
                    treeValue: occ.deceased ? tr('فوت‌شده') : tr('زنده'),
                    userValue: tr('فوت‌شده'),
                    person: occ,
                    notes: notes,
                  );
                }
              }
              n.aux['spAlive'] = '0';
              _advance();
            },
          ),
          const SizedBox(height: 8),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'spSurname':
        return _card([
          Text(trf('فامیلی {0}', [n.aux['spName'] ?? tr('همسر')]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          _lineagePanel(n),
          const SizedBox(height: 12),
          _inputVal(surnameVal, (v) => _draftInputChanged('spSurname', v),
              hint: tr('فامیلی'), error: err.isNotEmpty),
          const SizedBox(height: 12),
          _nextBtn(() {
            final entered = surnameVal.trim();
            if (entered.isEmpty) {
              setState(() => err = tr('فامیلی را بنویسید یا «نداشت» بزنید'));
              return;
            }
            TreeStore.pushUndo(p!);
            n.aux.remove(_draftInputKey('spSurname'));
            final spId = n.aux['spPersonId'] ?? '';
            final occ = _byId(spId);
            if (occ != null && occ.surnameNow.isNotEmpty) {
              if (nameSimilarity(entered, occ.surnameNow) < 0.8) {
                _report(
                  kind: 'mismatch',
                  field: 'surname',
                  treeValue: occ.surnameNow,
                  userValue: entered,
                  person: occ,
                  notes: [tr('فامیلی همسر در شجره با ورودی کاربر یکی نیست')],
                );
              }
            }
            n.aux['spSurname'] = entered;
            n.surname = entered;
            _advance();
          }),
          _ghostBtn(tr('نداشت — رد می‌کنم'), () {
            TreeStore.pushUndo(p!);
            n.aux.remove(_draftInputKey('spSurname'));
            n.aux['spSurname'] = '';
            _advance();
          }),
          const SizedBox(height: 6),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);

      case 'spTribe':
        return _card([
          Text(trf('خانوادهٔ {0}', [n.aux['spName'] ?? tr('همسر')]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: brandInkOn,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
                Text(tr('از طایفهٔ بیگ‌زاده‌هاست؟'),
              textAlign: TextAlign.center,
              style: TextStyle(color: brandInkSub, fontSize: 14)),
          const SizedBox(height: 10),
          _lineagePanel(n),
          const SizedBox(height: 16),
          _chips(
            current: int.tryParse(n.aux['spTribe'] ?? '') ?? -1,
            yes: tr('بله'),
            no: tr('خیر'),
            onYes: () {
              TreeStore.pushUndo(p!);
              n.aux['spTribe'] = '1';
              n.tribe = 1;
              _advance();
            },
            onNo: () {
              TreeStore.pushUndo(p!);
              n.aux['spTribe'] = '0';
              n.tribe = 0;
              _advance();
            },
          ),
          const SizedBox(height: 8),
          _ghostBtn(tr('برگشت'), () {
            _back();
          }),
        ]);
    }
    // ناشناخته — ایمنی
    return _card([
            Text(tr('گام ناشناخته — لطفاً برگشت بزنید'),
          style: TextStyle(color: brandInkSub)),
      const SizedBox(height: 10),
      _ghostBtn(tr('برگشت'), () {
        _back();
      }),
    ]);
  }
}

// ═══════════════════════════════════════════════════════════════════
// جشن پایان — گل و ترقه
// ═══════════════════════════════════════════════════════════════════

class CelebrationScreen extends StatefulWidget {
  const CelebrationScreen({super.key});

  @override
  State<CelebrationScreen> createState() => _CelebrationScreenState();
}

class _CelebrationScreenState extends State<CelebrationScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl =
        AnimationController(vsync: this, duration: const Duration(seconds: 6))
          ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _ctrl,
            builder: (ctx, _) => CustomPaint(
              painter: ConfettiPainter(_ctrl.value),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🎉🌸', style: TextStyle(fontSize: 56)),
                  const SizedBox(height: 14),
                        Text(
                    tr('شجره‌نامه شما تکمیل شد!'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: brandInk,
                        fontSize: 24,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                        Text(
                    tr('به پاس همکاری شما، شجره‌نامه از این پس در منوی «بیشتر» ') +
                    tr('در دسترس است و گزینهٔ «نسبت» به جایگاه خودش بازگشت.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: brandInkSub, fontSize: 14.5, height: 1.8),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: brandGreen,
                        foregroundColor: brandInkOn,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 34, vertical: 14)),
                    onPressed: () => Navigator.of(context).pop(),
                    child:       Text(tr('ممنون!'),
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ConfettiPainter extends CustomPainter {
  final double t;
  ConfettiPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = Random(7);
    const colors = [
      Color(0xFFFFC94D),
      Color(0xFFFF6B6B),
      Color(0xFF6BCB77),
      Color(0xFF4D96FF),
      Color(0xFFFF9FF3),
      brandGreen,
    ];
    for (var i = 0; i < 90; i++) {
      final speed = 0.35 + rnd.nextDouble() * 0.5;
      final x = rnd.nextDouble() * size.width;
      final baseY = rnd.nextDouble() * size.height;
      final y = ((baseY + t * size.height * speed) % (size.height + 40)) - 20;
      final rot = (t * 6.28 * (rnd.nextDouble() > 0.5 ? 1 : -1)) +
          rnd.nextDouble() * 6.28;
      final paint = Paint()..color = colors[i % colors.length].withOpacity(.85);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      if (i % 3 == 0) {
        // گلبرگ
        final petal = Path()
          ..moveTo(0, -7)
          ..quadraticBezierTo(7, -2, 0, 7)
          ..quadraticBezierTo(-7, -2, 0, -7);
        canvas.drawPath(petal, paint);
      } else {
        // ترقه
        canvas.drawRect(
            Rect.fromCenter(center: Offset.zero, width: 7, height: 11), paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ConfettiPainter old) => old.t != t;
}
