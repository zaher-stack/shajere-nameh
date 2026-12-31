import 'dart:async';
import 'i18n.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat.dart';
import 'data.dart';
import 'session.dart';

/// وضعیت مصاحبهٔ شجره‌نامه — کاملاً محلی، قابل ادامه در هر زمان
/// (روی هر دستگاه با همان حساب کاربری).
///
/// هر «شاخه» = یک TNode؛ هر TNode یک زنجیرهٔ قدم‌به‌قدم دارد و پاسخ‌ها
/// بلافاصله در `village`/گزارش‌ها/نودها می‌نشینند. گزارش‌ها فقط برای
/// مغایرت‌ها و اسم‌هایی که در شجره نبوده و کاربر نوشته — و آن‌هم لحظهٔ
/// بسته شدن همان شاخه — به کانال admin فرستاده می‌شوند.

class TNode {
  String id;
  String
      kind; // self | marriedin | ancestry | sibling | child | siblist | childrenlist
  String section; // family | paternal | maternal
  String slotAnchor; // personId میزبان جایگاه ('' = مجازی/جدید)
  String slotField; // f | m | pid | self | child | sib
  String personId; // شناسهٔ خودِ این شخص در شجره (در صورت وجود)
  String prefill; // پیش‌نویس نام از شجره یا همان چیزی که کاربر قبلاً نوشت
  String name;
  int alive; // -1 نه، 1 زنده، 0 فوت
  String surname;
  int surnameSkip; // 1 رد شد
  int tribe; // -1 نه، 0 خیر، 1 بله
  int marital; // -1 نه، 0 مجرد، 1 متاهل
  String step;
  int depth;
  bool done;
  bool deferred; // شاخهٔ نگه‌داشته‌شده برای ادامهٔ بعدی؛ حذف یا تکمیل نشده
  List<Map<String, String>> entries; // برای گام‌های فهرستی
  List<Map<String, dynamic>> reports;
  Map<String, String> aux; // حافظهٔ کمکی گام‌ها (spName, spPersonId, …)

  TNode({
    required this.id,
    required this.kind,
    required this.section,
    this.slotAnchor = '',
    this.slotField = 'self',
    this.personId = '',
    this.prefill = '',
    this.name = '',
    this.alive = -1,
    this.surname = '',
    this.surnameSkip = 0,
    this.tribe = -1,
    this.marital = -1,
    this.step = '',
    this.depth = 0,
    this.done = false,
    this.deferred = false,
    List<Map<String, String>>? entries,
    List<Map<String, dynamic>>? reports,
    Map<String, String>? aux,
  })  : entries = entries ?? <Map<String, String>>[],
        reports = reports ?? <Map<String, dynamic>>[],
        aux = aux ?? <String, String>{};

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'section': section,
        'slotAnchor': slotAnchor,
        'slotField': slotField,
        'personId': personId,
        'prefill': prefill,
        'name': name,
        'alive': alive,
        'surname': surname,
        'surnameSkip': surnameSkip,
        'tribe': tribe,
        'marital': marital,
        'step': step,
        'depth': depth,
        'done': done,
        'deferred': deferred,
        'entries': entries,
        'reports': reports,
        'aux': aux,
      };

  factory TNode.fromJson(Map<String, dynamic> j) => TNode(
        id: j['id'] as String? ?? '',
        kind: j['kind'] as String? ?? '',
        section: j['section'] as String? ?? '',
        slotAnchor: j['slotAnchor'] as String? ?? '',
        slotField: j['slotField'] as String? ?? 'self',
        personId: j['personId'] as String? ?? '',
        prefill: j['prefill'] as String? ?? '',
        name: j['name'] as String? ?? '',
        alive: j['alive'] as int? ?? -1,
        surname: j['surname'] as String? ?? '',
        surnameSkip: j['surnameSkip'] as int? ?? 0,
        tribe: j['tribe'] as int? ?? -1,
        marital: j['marital'] as int? ?? -1,
        step: j['step'] as String? ?? '',
        depth: j['depth'] as int? ?? 0,
        done: j['done'] as bool? ?? false,
        deferred: j['deferred'] as bool? ?? false,
        entries: (j['entries'] as List?)
                ?.map((e) => Map<String, String>.from(e as Map))
                .toList() ??
            <Map<String, String>>[],
        reports: (j['reports'] as List?)
                ?.map((e) => Map<String, dynamic>.from(e as Map))
                .toList() ??
            <Map<String, dynamic>>[],
        aux: (j['aux'] as Map?)
                ?.map((k, v) => MapEntry(k.toString(), v.toString())) ??
            <String, String>{},
      );
}

class TreeProgress {
  int intro = 0; // 0 معرفی دیده نشده، 1 دیده شده
  int marital = -1; // -1 نپرسیده، 0 مجرد، 1 متاهل
  int celebrating = 0;
  String village = '';
  int villageAsked = 0;
  List<TNode> queue = [];
  List<Map<String, dynamic>> reportQueue = [];
  List<String> undo = [];
  final Set<String> _seenKeys = {};

  static const kSectionsOrder = ['family', 'paternal', 'maternal'];

  static String sectionTitle(String s) => switch (s) {
        'family' => tr('خانواده خودم'),
        'paternal' => tr('شجره پدری'),
        'maternal' => tr('شجره مادری'),
        _ => s,
      };

  bool get familyDone => marital == 0 || _sectionDone('family');
  bool get paternalDone => _sectionDone('paternal');
  bool get maternalDone => _sectionDone('maternal');

  bool _sectionDone(String s) {
    if (marital == -1) return false;
    // بخش خانواده فقط برای متاهل‌ها وجود دارد
    if (s == 'family' && marital == 0) return true;
    return !queue.any((n) => n.section == s && !n.done);
  }

  /// همهٔ شاخه‌های ناتمام، از جمله شاخه‌هایی که موقتاً کنار گذاشته شده‌اند.
  int openCount(String s) =>
      queue.where((n) => n.section == s && !n.done).length;

  int activeCount(String s) =>
      queue.where((n) => n.section == s && !n.done && !n.deferred).length;

  int deferredCount(String s) =>
      queue.where((n) => n.section == s && !n.done && n.deferred).length;

  int get totalOpen => queue.where((n) => !n.done).length;

  int get totalDeferred => queue.where((n) => !n.done && n.deferred).length;

  bool get sectionsBuilt => queue.isNotEmpty;

  /// همه چیز تمام شده؟ (سوالات + همه شاخه‌ها + روستا)
  bool get allDone {
    if (marital == -1) return false;
    if (totalOpen > 0) return false;
    if (villageAsked == 0) return false;
    return true;
  }

  /// روستا فقط بعد از بسته شدن همه شاخه‌ها پرسیده می‌شود
  bool get villageReady => marital != -1 && totalOpen == 0 && villageAsked == 0;

  /// The next branch that should run automatically; deferred drafts are kept
  /// intact but deliberately skipped until the user resumes them.
  TNode? firstOpenInSection(String s) {
    for (final n in queue) {
      if (n.section == s && !n.done && !n.deferred) return n;
    }
    return null;
  }

  TNode? firstDeferredInSection(String s) {
    for (final n in queue) {
      if (n.section == s && !n.done && n.deferred) return n;
    }
    return null;
  }

  bool sectionHasOpen(String s) => queue.any((n) => n.section == s && !n.done);

  List<String> get sections {
    final out = <String>[];
    if (marital == 1) out.add('family');
    out.add('paternal');
    out.add('maternal');
    return out;
  }

  Map<String, dynamic> toJson({bool withUndo = true}) => {
        'intro': intro,
        'marital': marital,
        'celebrating': celebrating,
        'village': village,
        'villageAsked': villageAsked,
        'queue': queue.map((n) => n.toJson()).toList(),
        'reportQueue': reportQueue,
        if (withUndo) 'undo': undo,
        'seen': _seenKeys.toList(),
      };

  void fromJson(Map<String, dynamic> j) {
    intro = j['intro'] as int? ?? 0;
    marital = j['marital'] as int? ?? -1;
    celebrating = j['celebrating'] as int? ?? 0;
    village = j['village'] as String? ?? '';
    villageAsked = j['villageAsked'] as int? ?? 0;
    queue = (j['queue'] as List?)
            ?.map((e) => TNode.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList() ??
        <TNode>[];
    // Earlier versions marked "I don't know" drafts as completed. Restore
    // those as resumable deferred branches instead of losing them as done.
    for (final node in queue) {
      if (!node.done || node.aux['unknown'] != '1') continue;
      node.done = false;
      node.deferred = true;
      node.aux.remove('unknown');
      if (node.step == '__done__' || node.step.isEmpty) {
        node.step = TreeStore.stepsFor(node).first;
      }
    }
    reportQueue = (j['reportQueue'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        <Map<String, dynamic>>[];
    undo =
        (j['undo'] as List?)?.map((e) => e.toString()).toList() ?? <String>[];
    _seenKeys
      ..clear()
      ..addAll((j['seen'] as List?)?.map((e) => e.toString()) ?? const []);
  }

  bool dedupReport(Map<String, dynamic> rep) {
    final key = '${rep['kind']}|${rep['field']}|${rep['treeValue']}|'
        '${rep['userValue']}|${rep['pname']}';
    if (_seenKeys.contains(key)) return false;
    _seenKeys.add(key);
    return true;
  }

  String snapshot() => jsonEncode(toJson(withUndo: false));
}

class _TreeStoreSave {
  final String key;
  final String snapshot;
  final TreeProgress progress;
  final String uid;
  final Completer<void> completer = Completer<void>();

  _TreeStoreSave({
    required this.key,
    required this.snapshot,
    required this.progress,
    required this.uid,
  });
}

/// نقطهٔ ورود + مخزن پایدار + اطلاع‌رسان تکمیل‌شدن (برای تعویض تب)
class TreeStore {
  static final ValueNotifier<bool> complete = ValueNotifier<bool>(false);
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static TreeProgress? _p;
  static String _uid = '';
  static final List<_TreeStoreSave> _pendingSaves = <_TreeStoreSave>[];
  static bool _saving = false;
  static Completer<void>? _saveIdle;
  static Future<void> _reportFlush = Future<void>.value();
  @visibleForTesting
  static Future<bool> Function(String, Map<String, dynamic>) reportSender =
      ChatService.post;

  static String _keyFor(String uid) => 'tree_prog_$uid';

  static Future<TreeProgress> load() async {
    final uid = Session.myId;
    if (_p != null && _uid == uid) return _p!;
    await _waitForSaves();
    // The session could have changed while this load waited for queued writes.
    // Restart against the current identity instead of installing stale data.
    if (Session.myId != uid) return load();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyFor(uid));
    final p = TreeProgress();
    if (raw != null && raw.isNotEmpty) {
      try {
        p.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    if (Session.myId != uid) return load();
    _uid = uid;
    _p = p;
    complete.value = p.marital != -1 && p.villageAsked == 1 && p.totalOpen == 0;
    return p;
  }

  static Future<void> save() {
    final p = _p;
    if (p == null) return Future<void>.value();

    // Bind the write to the identity that loaded this in-memory progress.
    // A logout or a fast account switch must never copy one member's draft to
    // another member's SharedPreferences key.
    final uid = _uid;
    final request = _TreeStoreSave(
      key: _keyFor(uid),
      snapshot: jsonEncode(p.toJson()),
      progress: p,
      uid: uid,
    );
    if (_saving) {
      _pendingSaves.add(request);
    } else {
      _saving = true;
      _saveIdle = Completer<void>();
      // Start the first write now; later snapshots are serialized by the queue.
      unawaited(_writeSave(request));
    }
    return request.completer.future;
  }

  static Future<void> _writeSave(_TreeStoreSave request) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(request.key, request.snapshot);
      if (identical(_p, request.progress) && _uid == request.uid) {
        complete.value = request.progress.marital != -1 &&
            request.progress.villageAsked == 1 &&
            request.progress.totalOpen == 0;
        revision.value++;
      }
      request.completer.complete();
    } catch (error, stackTrace) {
      request.completer.completeError(error, stackTrace);
    } finally {
      if (_pendingSaves.isNotEmpty) {
        unawaited(_writeSave(_pendingSaves.removeAt(0)));
      } else {
        _saving = false;
        final idle = _saveIdle;
        _saveIdle = null;
        if (idle != null && !idle.isCompleted) idle.complete();
      }
    }
  }

  static Future<void> _waitForSaves() async {
    final idle = _saveIdle;
    if (idle != null) await idle.future;
  }

  /// Put a branch aside without changing its answers, current step, or identity.
  /// It remains pending and can be resumed from the interview, chart, or section
  /// list at any later time.
  static void defer(TNode node) {
    node.done = false;
    node.deferred = true;
  }

  static void resume(TNode node) {
    node.done = false;
    node.deferred = false;
  }

  /// Legacy compatibility helper. [TreeProgress.fromJson] migrates old completed
  /// unknown drafts to deferred branches; new UI uses [defer] directly.
  static void closeAsUnknown(TNode node) {
    node.done = true;
    node.step = '__done__';
    node.aux['unknown'] = '1';
    node.deferred = false;
  }

  static void reopen(TNode node) {
    node.done = false;
    node.deferred = false;
    node.aux.remove('unknown');
    node.aux.remove('resumeNodeId');
    node.step = stepsFor(node).first;
  }

  static TreeProgress get progress {
    // همیشه بعد از load صدا زده می‌شود
    return _p ?? TreeProgress();
  }

  static Future<void> reset() async {
    final uid = Session.myId.isNotEmpty ? Session.myId : _uid;
    await _waitForSaves();
    _uid = uid;
    _p = TreeProgress();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyFor(uid));
    complete.value = false;
    revision.value++;
  }

  @visibleForTesting
  static Future<void> clearMemoryCacheForTesting() async {
    await _waitForSaves();
    _p = null;
    _uid = '';
    complete.value = false;
  }

  static void pushUndo(TreeProgress p) {
    p.undo.add(p.snapshot());
    if (p.undo.length > 40) p.undo.removeAt(0);
  }

  static bool popUndo(TreeProgress p) {
    if (p.undo.isEmpty) return false;
    final raw = p.undo.removeLast();
    try {
      final keepUndo = List<String>.from(p.undo);
      p.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      p.undo = keepUndo;
    } catch (_) {
      return false;
    }
    return true;
  }

  /// گزارش مغایرت/اسم جدید — لحظهٔ بسته شدن شاخه ارسال می‌شود
  static void enqueueReport(TreeProgress p, Map<String, dynamic> rep) {
    final now = DateTime.now().millisecondsSinceEpoch;
    rep.putIfAbsent('ts', () => now);
    rep['t'] = now;
    rep.putIfAbsent(
        'id',
        () =>
            'tr_${now}_${(rep['userValue'] ?? '').hashCode.toRadixString(36)}');
    rep['reporter'] = Session.myId;
    rep['rname'] = _reporterName();
    if (p.dedupReport(rep)) p.reportQueue.add(rep);
  }

  static String _reporterName() {
    try {
      final me = AppData.instance.byId(Session.myId);
      if (me != null) return me.name;
    } catch (_) {}
    return '';
  }

  /// Send discrepancies as soon as they are recorded. Calls are serialized so
  /// rapid consecutive answers cannot race or lose an unsent report.
  static Future<void> flushReports(TreeProgress p) {
    final next = _reportFlush.then((_) => _flushReportsNow(p));
    _reportFlush = next.catchError((_) {});
    return next;
  }

  static Future<void> _flushReportsNow(TreeProgress p) async {
    if (p.reportQueue.isEmpty) return;
    final batch = List<Map<String, dynamic>>.from(p.reportQueue);
    // Keep the queue persisted until the server confirms delivery.
    await save();
    for (final rep in batch) {
      var sent = false;
      try {
        sent = await reportSender('tree_reports', {
          'ty': 'treerep',
          ...rep,
        });
      } catch (_) {}
      if (sent) {
        final id = '${rep['id'] ?? ''}';
        p.reportQueue.removeWhere((queued) => '${queued['id'] ?? ''}' == id);
      }
    }
    await save();
  }

  // ── سازنده‌های نود ────────────────────────────────────────────────

  static TNode newNode({
    required String kind,
    required String section,
    String slotAnchor = '',
    String slotField = 'self',
    String personId = '',
    String prefill = '',
    int depth = 0,
    String? step,
  }) {
    final n = TNode(
      id: 'n${DateTime.now().microsecondsSinceEpoch}',
      kind: kind,
      section: section,
      slotAnchor: slotAnchor,
      slotField: slotField,
      personId: personId,
      prefill: prefill,
      depth: depth,
    );
    n.step = step ?? stepsFor(n).first;
    return n;
  }

  /// زنجیرهٔ گام‌های هر نوع نود (قدم‌به‌قدم، فوری)
  static List<String> stepsFor(TNode n) {
    switch (n.kind) {
      case 'self':
        return ['childrenList'];
      case 'chartperson':
        return ['name', 'father', 'mother', 'alive', 'surname'];
      case 'marriedin':
        return ['name', 'alive', 'surname', 'tribe', 'father', 'mother'];
      case 'ancestry':
        // First confirm the person, then follow each parent branch immediately.
        // Personal details and lateral siblings come only after both parent
        // lines have been explored.
        return ['name', 'father', 'mother', 'alive', 'surname', 'siblings'];
      case 'sibling':
        return [
          'name',
          'alive',
          'surname',
          if (n.marital != 0) 'marital',
          if (n.marital == 1) 'spName',
          'spAlive',
          'spSurname',
          'spTribe',
          'spFather',
          'spMother',
          if (n.marital == 1 || n.marital == 0) 'childrenList',
        ];
      case 'child':
        return [
          'name',
          'alive',
          'surname',
          if (n.marital != 0) 'marital',
          if (n.marital == 1) 'spName',
          'spAlive',
          'spSurname',
          'spTribe',
          'spFather',
          'spMother',
          if (n.marital == 1) 'childrenList',
        ];
      case 'siblist':
        return ['siblings'];
      case 'childrenlist':
        return ['childrenList'];
    }
    return ['name'];
  }

  static int stepIndex(TNode n) {
    final s = stepsFor(n);
    final i = s.indexOf(n.step);
    return i < 0 ? 0 : i;
  }

  static String? nextStep(TNode n) {
    final s = stepsFor(n);
    final i = s.indexOf(n.step);
    if (i < 0 || i + 1 >= s.length) return null;
    return s[i + 1];
  }

  static void gotoStep(TreeProgress p, TNode n, String step) {
    n.step = step;
    // اگر شرط‌ها عوض شد و گام فعلی دیگر معتبر نیست، نزدیک‌ترین برگ
    if (!stepsFor(n).contains(step)) {
      n.step = stepsFor(n).first;
    }
  }
}
