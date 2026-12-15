import 'dart:convert';

import 'package:bagzadeh_baneh/tree_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deferred branches remain open, persist, and resume at the same step',
      () {
    final progress = TreeProgress();
    final deferred = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'person-1',
      slotField: 'f',
      depth: 2,
      step: 'father',
    )
      ..name = 'حسن'
      ..aux['draftInput_father'] = 'علی';
    final active = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'person-2',
      slotField: 'm',
      depth: 2,
      step: 'name',
    );
    progress.queue = <TNode>[deferred, active];
    progress.marital = 1;

    TreeStore.defer(deferred);

    expect(deferred.done, isFalse);
    expect(progress.openCount('paternal'), 2);
    expect(progress.activeCount('paternal'), 1);
    expect(progress.deferredCount('paternal'), 1);
    expect(progress.totalDeferred, 1);
    expect(progress.firstOpenInSection('paternal'), same(active));
    expect(progress.firstDeferredInSection('paternal'), same(deferred));
    expect(progress.villageReady, isFalse);

    final restored = TreeProgress()
      ..fromJson(
          jsonDecode(jsonEncode(progress.toJson())) as Map<String, dynamic>);
    final restoredDraft = restored.firstDeferredInSection('paternal')!;
    expect(restoredDraft.step, 'father');
    expect(restoredDraft.name, 'حسن');
    expect(restoredDraft.aux['draftInput_father'], 'علی');
    expect(restoredDraft.deferred, isTrue);
    expect(restoredDraft.done, isFalse);

    TreeStore.resume(restoredDraft);
    expect(restoredDraft.step, 'father');
    expect(restoredDraft.name, 'حسن');
    expect(restoredDraft.aux['draftInput_father'], 'علی');
    expect(restoredDraft.deferred, isFalse);
    expect(restored.firstOpenInSection('paternal'), same(restoredDraft));
  });

  test('older progress records default to non-deferred', () {
    final node = TNode.fromJson(<String, dynamic>{
      'id': 'legacy',
      'kind': 'ancestry',
      'section': 'paternal',
      'step': 'name',
    });

    expect(node.deferred, isFalse);
    expect(node.done, isFalse);
  });

  test('old completed unknown branches migrate to resumable drafts', () {
    final progress = TreeProgress()
      ..fromJson(<String, dynamic>{
        'queue': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'legacy-unknown',
            'kind': 'ancestry',
            'section': 'paternal',
            'slotAnchor': 'person-1',
            'slotField': 'f',
            'step': '__done__',
            'done': true,
            'aux': <String, String>{'unknown': '1'},
          },
        ],
      });

    final migrated = progress.queue.single;
    expect(migrated.done, isFalse);
    expect(migrated.deferred, isTrue);
    expect(migrated.step, 'name');
    expect(migrated.aux.containsKey('unknown'), isFalse);
    expect(progress.firstDeferredInSection('paternal'), same(migrated));
  });
}
