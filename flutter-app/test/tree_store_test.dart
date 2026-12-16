import 'dart:convert';

import 'package:bagzadeh_baneh/session.dart';
import 'package:bagzadeh_baneh/tree_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('interview progress survives logout and a cold reload', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TreeStore.clearMemoryCacheForTesting();
    Session.reset();
    Session.myId = 'member-7';
    await TreeStore.reset();

    final progress = await TreeStore.load();
    progress
      ..marital = 1
      ..village = 'سنه';
    final draft = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'person-1',
      slotField: 'f',
      depth: 1,
      step: 'father',
    )
      ..name = 'پدر ثبت‌شده در پیش‌نویس'
      ..aux['draftInput_father'] = 'نام در حال تایپ';
    progress.queue = <TNode>[draft];
    await TreeStore.save();

    // Logout removes only account markers; it must not delete the user's draft.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('unlocked', true);
    await prefs.setString('my_id', 'member-7');
    await prefs.remove('unlocked');
    await prefs.remove('my_id');
    Session.reset();
    expect(prefs.getString('tree_prog_member-7'), isNotNull);

    // Drop statics to model a fresh application process, then authenticate
    // the same account and read the serialized draft back from disk.
    await TreeStore.clearMemoryCacheForTesting();
    Session.myId = 'member-7';
    final restored = await TreeStore.load();
    expect(restored.marital, 1);
    expect(restored.village, 'سنه');
    expect(restored.queue, hasLength(1));
    expect(restored.queue.single.step, 'father');
    expect(restored.queue.single.name, 'پدر ثبت‌شده در پیش‌نویس');
    expect(restored.queue.single.aux['draftInput_father'], 'نام در حال تایپ');
  });

  test('saving after an account switch stays under the original user key',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TreeStore.clearMemoryCacheForTesting();
    Session.reset();
    Session.myId = 'member-a';
    await TreeStore.reset();
    final firstUserProgress = await TreeStore.load();
    firstUserProgress.village = 'فقط برای عضو الف';
    await TreeStore.save();

    Session.myId = 'member-b';
    await TreeStore.save();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('tree_prog_member-a'), isNotNull);
    expect(prefs.getString('tree_prog_member-b'), isNull,
        reason: 'پیشرفتِ عضو الف نباید زیر کلید عضو ب نوشته شود');

    await TreeStore.clearMemoryCacheForTesting();
    final secondUserProgress = await TreeStore.load();
    expect(secondUserProgress.village, isEmpty);
  });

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
