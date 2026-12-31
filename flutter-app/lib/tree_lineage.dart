import 'data.dart';
import 'i18n.dart';
import 'tree_scope.dart';
import 'tree_store.dart';

/// Builds a readable route from the profile person to an interview subject.
/// Edges come only from stored parent/partner/sibling IDs or from a named,
/// accepted local interview draft; visual position is never used as kinship.
class TreeLineageBuilder {
  final AppData data;
  final TreeProgress progress;
  final TreeScope scope;
  final String rootId;

  final Map<String, String> _names = <String, String>{};
  final Map<String, List<_LineageEdge>> _edges = <String, List<_LineageEdge>>{};
  final Set<String> _edgeKeys = <String>{};
  late final String _profileLabel;

  TreeLineageBuilder({
    required this.data,
    required this.progress,
    required this.scope,
    required this.rootId,
  }) {
    final root = data.byId(rootId);
    _profileLabel =
        trf('{0} (کاربر پروفایل)', [root == null ? tr('شما') : scope.nameFor(root)]);
    _build();
  }

  /// Returns ordered display segments. Each segment after the first is
  /// formatted as a relationship from the previous person to the next one.
  List<String> forTask(
    TNode task, {
    required String step,
    Person? occupant,
    Person? knownParent,
    String pendingName = '',
    String pendingParentName = '',
  }) {
    if (step == 'name') {
      return _nameStepPath(
        task,
        occupant: occupant,
        pendingName: pendingName,
      );
    }

    if (step == 'spName') {
      return _spousePath(task, pendingName: pendingName);
    }
    if (step == 'spFather' || step == 'spMother') {
      final path = _spousePath(task);
      return _appendParent(path, task, step,
          knownParent: knownParent, pendingName: pendingParentName);
    }
    if (step == 'spAlive' || step == 'spSurname' || step == 'spTribe') {
      return _spousePath(task);
    }
    if (step == 'father' || step == 'mother') {
      return _appendParent(
        _personPath(task, occupant: occupant),
        task,
        step,
        knownParent: knownParent,
        pendingName: pendingParentName,
      );
    }
    return _personPath(task, occupant: occupant);
  }

  void _build() {
    for (final person in data.persons.values) {
      if (!scope.canSee(person.id)) continue;
      _names[person.id] = scope.nameFor(person);
    }

    // Parent/child links: the child record is the source of truth for the
    // relationship and for whether the person occupies the father or mother
    // slot.
    for (final child in data.persons.values) {
      if (!_names.containsKey(child.id)) continue;
      for (final parentId in <String>[child.fatherId, child.motherId]) {
        if (parentId.isEmpty || !_names.containsKey(parentId)) continue;
        final parent = data.byId(parentId);
        if (parent == null || !data.isParentOf(parentId, child.id)) continue;
        final parentRole = _parentRole(child, parentId);
        _connect(
          child.id,
          parentId,
          '$parentRoleِ ${_nameOf(child.id)}',
          trf('فرزندِ {0}', [_nameOf(parentId)]),
        );
      }
    }

    final partnerPairs = <String>{};
    for (final person in data.persons.values) {
      if (!_names.containsKey(person.id)) continue;
      final partnerId = data.partnerIdOf(person.id);
      if (partnerId == null ||
          !_names.containsKey(partnerId) ||
          !data.arePartners(person.id, partnerId)) {
        continue;
      }
      final pair = <String>[person.id, partnerId]..sort();
      if (!partnerPairs.add(pair.join('|'))) continue;
      _connect(
        person.id,
        partnerId,
        trf('همسرِ {0}', [_nameOf(person.id)]),
        trf('همسرِ {0}', [_nameOf(partnerId)]),
      );
    }

    final siblingPairs = <String>{};
    for (final person in data.persons.values) {
      if (!_names.containsKey(person.id)) continue;
      for (final siblingId in data.siblingsIds(person.id)) {
        if (!_names.containsKey(siblingId) ||
            !data.areSiblings(person.id, siblingId)) {
          continue;
        }
        final pair = <String>[person.id, siblingId]..sort();
        if (!siblingPairs.add(pair.join('|'))) continue;
        final other = data.byId(siblingId);
        if (other == null) continue;
        _connect(
          person.id,
          siblingId,
          '${_siblingWord(other.gender)}ِ ${_nameOf(person.id)}',
          '${_siblingWord(person.gender)}ِ ${_nameOf(siblingId)}',
        );
      }
    }

    // Interview-accepted links are local drafts until reviewed. They are
    // included in the route, but the chart renders them as proposed/dashed
    // connections rather than silently changing AppData.
    for (final task in progress.queue) {
      if (!scope.canInterview(task)) continue;
      final targetKey = _taskKey(task);
      if (targetKey == null) continue;
      final anchorKey = _resolveReference(task.slotAnchor);
      if (anchorKey == null || targetKey == anchorKey) continue;
      switch (task.kind) {
        case 'ancestry':
          if (task.slotField == 'f') {
            _connect(
              targetKey,
              anchorKey,
              trf('فرزندِ {0}', [_nameOf(targetKey)]),
              trf('پدرِ {0}', [_nameOf(anchorKey)]),
              proposed: true,
            );
          } else if (task.slotField == 'm') {
            _connect(
              targetKey,
              anchorKey,
              trf('فرزندِ {0}', [_nameOf(targetKey)]),
              trf('مادرِ {0}', [_nameOf(anchorKey)]),
              proposed: true,
            );
          }
          break;
        case 'child':
          final anchor = data.byId(anchorKey);
          final child = data.byId(task.personId);
          final parentRole = child != null &&
                  (child.fatherId == anchorKey || child.motherId == anchorKey)
              ? _parentRole(child, anchorKey)
              : _parentRoleFromGender(anchor?.gender);
          _connect(
            anchorKey,
            targetKey,
            trf('فرزندِ {0}', [_nameOf(anchorKey)]),
            '$parentRoleِ ${_nameOf(targetKey)}',
            proposed: true,
          );
          break;
        case 'sibling':
          _connect(
            anchorKey,
            targetKey,
            '${_siblingWordForKey(targetKey)}ِ ${_nameOf(anchorKey)}',
            '${_siblingWordForKey(anchorKey)}ِ ${_nameOf(targetKey)}',
            proposed: true,
          );
          break;
        case 'marriedin':
          _connect(
            anchorKey,
            targetKey,
            trf('همسرِ {0}', [_nameOf(anchorKey)]),
            trf('همسرِ {0}', [_nameOf(targetKey)]),
            proposed: true,
          );
          break;
      }
    }

    // A spouse typed during the interview is also an accepted local draft
    // relationship and can be part of the path to that spouse's parents.
    for (final task in progress.queue) {
      final spouseName = (task.aux['spName'] ?? '').trim();
      if (spouseName.isEmpty ||
          !scope.canInterview(task) ||
          scope.degreeForTask(task) >= 4) {
        continue;
      }
      final ownerKey = _taskKey(task);
      final spouseKey = _spouseKey(task);
      if (ownerKey == null || spouseKey == null || ownerKey == spouseKey)
        continue;
      _connect(
        ownerKey,
        spouseKey,
        trf('همسرِ {0}', [_nameOf(ownerKey)]),
        trf('همسرِ {0}', [_nameOf(spouseKey)]),
        proposed: true,
      );
    }
  }

  void _connect(
    String from,
    String to,
    String fromTo,
    String toFrom, {
    bool proposed = false,
  }) {
    if (from == to || !_names.containsKey(from) || !_names.containsKey(to)) {
      return;
    }
    _addDirected(from, to, fromTo, proposed: proposed);
    _addDirected(to, from, toFrom, proposed: proposed);
  }

  void _addDirected(
    String from,
    String to,
    String relation, {
    required bool proposed,
  }) {
    final key = '$from\u0000$to\u0000$relation';
    // Recorded data is built first, so when a draft repeats an exact stored
    // relationship the route continues to present it as verified.
    if (!_edgeKeys.add(key)) return;
    _edges.putIfAbsent(from, () => <_LineageEdge>[])
      ..add(_LineageEdge(to, relation, proposed: proposed));
  }

  String? _taskKey(TNode task) {
    if (task.personId.isNotEmpty && _names.containsKey(task.personId)) {
      return task.personId;
    }
    if (task.name.trim().isEmpty) return null;
    final key = 'draft:${task.id}';
    _names.putIfAbsent(key, () => task.name.trim());
    return key;
  }

  String? _spouseKey(TNode task) {
    final spouseId = task.aux['spPersonId'] ?? '';
    if (spouseId.isNotEmpty && _names.containsKey(spouseId)) return spouseId;
    final spouseName = (task.aux['spName'] ?? '').trim();
    if (spouseName.isEmpty || scope.degreeForTask(task) >= 4) return null;
    final key = 'draft-spouse:${task.id}';
    _names.putIfAbsent(key, () => spouseName);
    return key;
  }

  String? _resolveReference(String reference) {
    if (reference.isEmpty) return null;
    if (reference.startsWith('draft:')) {
      final id = reference.substring('draft:'.length);
      for (final task in progress.queue) {
        if (task.id == id) return _taskKey(task);
      }
      return null;
    }
    if (reference.startsWith('draft-spouse:')) {
      final id = reference.substring('draft-spouse:'.length);
      for (final task in progress.queue) {
        if (task.id == id) return _spouseKey(task);
      }
      return null;
    }
    return _names.containsKey(reference) ? reference : null;
  }

  List<String> _nameStepPath(
    TNode task, {
    Person? occupant,
    required String pendingName,
  }) {
    final rejectedId = task.aux['rejectedTreePersonId'] ?? '';
    if (rejectedId.isNotEmpty && occupant?.id == rejectedId) {
      // A candidate the user has explicitly rejected must not remain the
      // route's apparent answer while they enter a correction.
      occupant = null;
    }
    if (task.kind == 'chartperson' || task.slotField == 'self') {
      final key = occupant?.id ?? _taskKey(task);
      if (key != null) return _pathTo(key) ?? _unlinkedPath();
    }

    final anchorKey = _resolveReference(task.slotAnchor);
    final path =
        anchorKey == null ? <String>[_profileLabel] : _pathTo(anchorKey);
    if (path == null) return _unlinkedPath();
    final anchorName = anchorKey == null ? tr('این شخص') : _nameOf(anchorKey);
    final relation = _roleForSlot(task.slotField, anchorName);
    final proposedName =
        occupant == null ? pendingName.trim() : _nameOf(occupant.id);
    final suffix = occupant != null
        ? tr(' (در انتظار تأیید)')
        : proposedName.isNotEmpty
            ? tr(' (پیش‌نویس؛ در انتظار ثبت)')
            : '';
    final value = proposedName.isEmpty ? tr('نام در انتظار پاسخ') : proposedName;
    return <String>[...path, '$relation: $value$suffix'];
  }

  List<String> _personPath(TNode task, {Person? occupant}) {
    final key = occupant?.id ?? _taskKey(task);
    if (key != null) return _pathTo(key) ?? _unlinkedPath();
    final anchorKey = _resolveReference(task.slotAnchor);
    if (anchorKey != null) {
      final path = _pathTo(anchorKey);
      if (path != null) return path;
    }
    return _unlinkedPath();
  }

  List<String> _spousePath(TNode task, {String pendingName = ''}) {
    final ownerKey = _taskKey(task);
    final ownerPath = ownerKey == null
        ? _unlinkedPath()
        : (_pathTo(ownerKey) ?? _unlinkedPath());
    final ownerName = ownerKey == null ? _roleForTask(task) : _nameOf(ownerKey);
    final spouseKey = _spouseKey(task);
    final spouseName = spouseKey == null
        ? (pendingName.trim().isNotEmpty
            ? pendingName.trim()
            : (task.aux['spName'] ?? '').trim())
        : _nameOf(spouseKey);
    final savedDraft = (task.aux['spPersonId'] ?? '').isEmpty &&
        (task.aux['spName'] ?? '').trim().isNotEmpty;
    final suffix = savedDraft
        ? tr(' (پیشنهادی · در انتظار بررسی)')
        : spouseName.isNotEmpty
            ? tr(' (پیش‌نویس؛ در انتظار ثبت)')
            : '';
    return <String>[
      ...ownerPath,
      trf('همسرِ {0}: {1}{2}', [ownerName, spouseName.isEmpty ? tr('نام در انتظار پاسخ') : spouseName, suffix]),
    ];
  }

  List<String> _appendParent(
    List<String> path,
    TNode task,
    String step, {
    Person? knownParent,
    required String pendingName,
  }) {
    final isMother = step == 'mother' || step == 'spMother';
    final personName = step.startsWith('sp')
        ? ((task.aux['spName'] ?? '').trim().isEmpty
            ? tr('همسر')
            : (task.aux['spName'] ?? '').trim())
        : _taskPersonName(task);
    final relation = '${isMother ? 'مادر' : 'پدر'}ِ $personName';
    final rejectedId = task.aux['rejected_$step'] ?? '';
    final rejectedParent =
        rejectedId.isNotEmpty && knownParent?.id == rejectedId;
    if (knownParent != null &&
        !rejectedParent &&
        scope.canSee(knownParent.id)) {
      return <String>[
        ...path,
        trf('{0}: {1} (در انتظار تأیید)', [relation, scope.nameFor(knownParent)]),
      ];
    }
    final typed = pendingName.trim();
    return <String>[
      ...path,
      '$relation: ${typed.isEmpty ? 'نام در انتظار پاسخ' : '$typed (در انتظار ثبت)'}',
    ];
  }

  List<String>? _pathTo(String target) {
    if (!_names.containsKey(target)) return null;
    if (!_names.containsKey(rootId)) return null;
    if (target == rootId) return <String>[_profileLabel];

    final previous = <String, _PreviousLineage>{};
    final visited = <String>{rootId};
    final queue = <String>[rootId];
    var found = false;
    while (queue.isNotEmpty && !found) {
      final current = queue.removeAt(0);
      for (final edge in _edges[current] ?? const <_LineageEdge>[]) {
        if (!_names.containsKey(edge.to) || !visited.add(edge.to)) continue;
        previous[edge.to] = _PreviousLineage(
          current,
          edge.relation,
          proposed: edge.proposed,
        );
        if (edge.to == target) {
          found = true;
          break;
        }
        queue.add(edge.to);
      }
    }
    if (!found) return null;

    final reversed = <String>[target];
    var current = target;
    while (current != rootId) {
      final previousStep = previous[current];
      if (previousStep == null) return null;
      current = previousStep.from;
      reversed.add(current);
    }
    final keys = reversed.reversed.toList();
    final segments = <String>[_profileLabel];
    for (final key in keys.skip(1)) {
      final step = previous[key];
      if (step == null) return null;
      final status = step.proposed ? tr(' (پیشنهادی · در انتظار بررسی)') : '';
      segments.add('${step.relation}: ${_nameOf(key)}$status');
    }
    return segments;
  }

  List<String> _unlinkedPath() => <String>[
        _profileLabel,
        tr('مسیر رابطه‌ایِ این فرد در دادهٔ قابل‌نمایش ثبت نشده است'),
      ];

  String _roleForSlot(String field, String anchorName) => switch (field) {
        'f' => trf('پدرِ {0}', [anchorName]),
        'm' => trf('مادرِ {0}', [anchorName]),
        'pid' => trf('همسرِ {0}', [anchorName]),
        'child' => trf('فرزندِ {0}', [anchorName]),
        'sib' => trf('خواهر یا برادرِ {0}', [anchorName]),
        _ => trf('فردِ مرتبط با {0}', [anchorName]),
      };

  String _taskPersonName(TNode task) {
    final key = _taskKey(task);
    if (key != null) return _nameOf(key);
    if (task.name.trim().isNotEmpty) return task.name.trim();
    if (task.prefill.trim().isNotEmpty) return task.prefill.trim();
    return _roleForTask(task);
  }

  String _roleForTask(TNode task) => switch (task.kind) {
        'ancestry' => task.slotField == 'f' ? tr('پدر') : tr('مادر'),
        'child' => tr('فرزند'),
        'sibling' => tr('خواهر یا برادر'),
        'marriedin' => tr('همسر'),
        _ => tr('این فرد'),
      };

  String _parentRole(Person child, String parentId) {
    if (child.fatherId == parentId && child.motherId == parentId) {
      final parent = data.byId(parentId);
      return parent?.gender == 'Female' ? tr('مادر') : tr('پدر');
    }
    if (child.fatherId == parentId) return tr('پدر');
    if (child.motherId == parentId) return tr('مادر');
    return tr('والد');
  }

  String _parentRoleFromGender(String? gender) => switch (gender) {
        'Male' => tr('پدر'),
        'Female' => tr('مادر'),
        _ => tr('والد'),
      };

  String _siblingWord(String gender) => switch (gender) {
        'Male' => tr('برادر'),
        'Female' => tr('خواهر'),
        _ => tr('خواهر یا برادر'),
      };

  String _siblingWordForKey(String key) {
    final person = data.byId(key);
    if (person != null) return _siblingWord(person.gender);
    return tr('خواهر یا برادر');
  }

  String _nameOf(String key) => _names[key] ?? tr('فرد');
}

class _LineageEdge {
  final String to;
  final String relation;
  final bool proposed;
  const _LineageEdge(this.to, this.relation, {this.proposed = false});
}

class _PreviousLineage {
  final String from;
  final String relation;
  final bool proposed;
  const _PreviousLineage(
    this.from,
    this.relation, {
    this.proposed = false,
  });
}
