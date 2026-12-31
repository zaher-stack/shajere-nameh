import 'data.dart';
import 'i18n.dart';
import 'tree_store.dart';

/// Privacy policy shared by the chart and the step-by-step interview.
///
/// Normal relatives are exposed through four relationship edges. The user's
/// own direct parent line is the only exception: it can continue upward, but
/// ancestors beyond degree four are name-only and can only be extended by
/// adding their father or mother.
class TreeScope {
  final AppData data;
  final String rootId;
  final Map<String, int> _degrees = <String, int>{};
  final Map<String, int> _ancestorDepth = <String, int>{};
  final Map<String, Set<String>> _partners = <String, Set<String>>{};

  TreeScope({required this.rootId, AppData? data})
      : data = data ?? AppData.instance {
    _build();
  }

  void _build() {
    if (rootId.isEmpty || data.byId(rootId) == null) return;

    // Make spouse links symmetric even if only one side is populated in data.
    for (final p in data.persons.values) {
      if (p.partnerId.isEmpty) continue;
      _partners.putIfAbsent(p.id, () => <String>{}).add(p.partnerId);
      _partners.putIfAbsent(p.partnerId, () => <String>{}).add(p.id);
    }

    // Shortest relationship path for ordinary relatives, bounded at degree 4.
    final q = <String>[rootId];
    _degrees[rootId] = 0;
    while (q.isNotEmpty) {
      final id = q.removeAt(0);
      final d = _degrees[id]!;
      if (d >= 4) continue;
      final p = data.byId(id);
      if (p == null) continue;
      final next = <String>[
        p.fatherId,
        p.motherId,
        ...(_partners[id] ?? const <String>{}),
        ...data.childrenIds(id),
      ];
      for (final other in next) {
        if (other.isEmpty ||
            data.byId(other) == null ||
            _degrees.containsKey(other)) {
          continue;
        }
        _degrees[other] = d + 1;
        q.add(other);
      }
    }

    // Unlimited direct parent line, used only for name/parent linkage past 4.
    final up = <String>[rootId];
    _ancestorDepth[rootId] = 0;
    while (up.isNotEmpty) {
      final id = up.removeAt(0);
      final d = _ancestorDepth[id]!;
      if (d >= 80) continue; // corrupt/cyclic data guard
      final p = data.byId(id);
      if (p == null) continue;
      for (final parentId in <String>[p.fatherId, p.motherId]) {
        if (parentId.isEmpty ||
            data.byId(parentId) == null ||
            _ancestorDepth.containsKey(parentId)) {
          continue;
        }
        _ancestorDepth[parentId] = d + 1;
        up.add(parentId);
      }
    }
  }

  int degreeOf(String id) => _degrees[id] ?? _ancestorDepth[id] ?? 999;

  int? directAncestorDepth(String id) => _ancestorDepth[id];

  bool isDirectAncestor(String id) => _ancestorDepth.containsKey(id);

  bool isNameOnlyAncestor(String id) =>
      (_ancestorDepth[id] ?? 0) > 4 && !_degrees.containsKey(id);

  bool canSee(String id) => _degrees.containsKey(id) || isDirectAncestor(id);

  /// Full chart name/detail access ends at the ordinary degree-four boundary.
  bool canSeeDetails(String id) => _degrees.containsKey(id);

  bool canEditBasic(String id) => canSee(id);

  bool canEditDetails(String id) => canSeeDetails(id);

  /// A parent at distance four is allowed; beyond that, only a direct ancestor
  /// can be continued (name-only).
  bool canAddParent(String id) =>
      canSee(id) && (degreeOf(id) < 4 || isDirectAncestor(id));

  bool canAddSibling(String id) => canSeeDetails(id) && degreeOf(id) + 2 <= 4;

  bool canAddSpouse(String id) => canSeeDetails(id) && degreeOf(id) < 4;

  bool canAddChild(String id) => canSeeDetails(id) && degreeOf(id) < 4;

  bool canExpandPerson(String id) => canSeeDetails(id) || isDirectAncestor(id);

  bool canSeePerson(Person p) => canSee(p.id);

  String nameFor(Person p) {
    if (isNameOnlyAncestor(p.id)) return p.displayName;
    if (!canSee(p.id)) return tr('اطلاعات محفوظ');
    return p.displayName;
  }

  /// Degree for a chart/interview task. Saved metadata takes precedence; the
  /// fallback supports older interview progress created before the chart.
  int degreeForTask(TNode n) {
    final saved = int.tryParse(n.aux['scopeDegree'] ?? '');
    if (saved != null) return saved;
    if (n.personId.isNotEmpty && data.byId(n.personId) != null) {
      return degreeOf(n.personId);
    }
    final anchorId = n.slotAnchor.startsWith('draft:')
        ? (n.aux['anchorDraftId'] ?? '')
        : n.slotAnchor;
    final anchor = anchorId.isEmpty ? 999 : degreeOf(anchorId);
    switch (n.kind) {
      case 'self':
        return 0;
      case 'siblist':
      case 'childrenlist':
        return anchor >= 999 ? n.depth : anchor;
      case 'sibling':
        return anchor >= 999 ? n.depth : anchor + 2;
      case 'child':
      case 'ancestry':
      case 'marriedin':
        return anchor >= 999 ? n.depth : anchor + 1;
      case 'chartperson':
        return n.depth;
      default:
        return n.depth;
    }
  }

  bool taskOnDirectAncestorLine(TNode n) {
    if (n.aux['ancestorLine'] == '1') return true;
    if (n.personId.isNotEmpty && isDirectAncestor(n.personId)) return true;
    if (n.kind == 'ancestry' && (n.slotField == 'f' || n.slotField == 'm')) {
      if (n.slotAnchor.startsWith('draft:')) {
        return n.aux['ancestorLine'] == '1';
      }
      if (n.slotAnchor.isNotEmpty && isDirectAncestor(n.slotAnchor)) {
        return true;
      }
    }
    return false;
  }

  bool canInterview(TNode n) {
    final d = degreeForTask(n);
    if (taskOnDirectAncestorLine(n)) return true;
    if (n.personId.isNotEmpty && canSee(n.personId)) return true;
    return d <= 4;
  }

  bool canListEntry(TNode listTask, String personId) =>
      personId.isEmpty || canSee(personId);

  bool canAddFromList(TNode listTask) {
    final anchorId = listTask.personId.isNotEmpty
        ? listTask.personId
        : (listTask.aux['anchorDraftId'] ?? listTask.slotAnchor);
    if (anchorId.isEmpty) return false;
    if (listTask.step == 'siblings') return canAddSibling(anchorId);
    if (listTask.step == 'childrenList') return canAddChild(anchorId);
    return false;
  }

  /// Safe interview steps under the chosen privacy boundary.
  List<String> permittedSteps(TNode n) {
    final steps = TreeStore.stepsFor(n);
    final degree = degreeForTask(n);
    final ancestorLine = taskOnDirectAncestorLine(n);

    if (ancestorLine && degree > 4) {
      return steps
          .where((s) => s == 'name' || s == 'father' || s == 'mother')
          .toList();
    }
    if (degree > 4) return <String>[];

    if (degree >= 4) {
      return steps.where((s) {
        if (s == 'siblings' || s == 'childrenList' || s == 'marital') {
          return false;
        }
        if (s.startsWith('sp')) return false;
        if ((s == 'father' || s == 'mother') && !ancestorLine) return false;
        return true;
      }).toList();
    }

    // At degree three a sibling would be degree five; spouse parents would
    // also cross the boundary. A direct ancestor may still add their own
    // father/mother, but no lateral branch is opened here.
    if (degree >= 3) {
      return steps
          .where((s) => s != 'siblings' && s != 'spFather' && s != 'spMother')
          .toList();
    }
    return steps;
  }

  /// Fill missing privacy metadata when a legacy interview node is opened.
  void stampTask(TNode n) {
    n.aux.putIfAbsent('scopeDegree', () => '${degreeForTask(n)}');
    if (taskOnDirectAncestorLine(n)) n.aux['ancestorLine'] = '1';
  }
}
