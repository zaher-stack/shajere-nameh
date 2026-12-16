import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/tree_lineage.dart';
import 'package:bagzadeh_baneh/tree_scope.dart';
import 'package:bagzadeh_baneh/tree_store.dart';
import 'package:flutter_test/flutter_test.dart';

Person _person({
  required String id,
  required String name,
  String fatherId = '',
  String motherId = '',
  String gender = 'Male',
}) =>
    Person(
      id: id,
      name: name,
      given: name,
      surnameNow: '',
      surnameAtBirth: '',
      nickname: '',
      gender: gender,
      deceased: true,
      fatherId: fatherId,
      motherId: motherId,
      partnerId: '',
      partnerName: '',
      birthYear: '',
      birthPlace: '',
      bio: '',
      mobile: '',
      address: '',
      profession: '',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppData data;
  late TreeScope scope;

  setUp(() async {
    data = AppData.instance;
    data.ensureLoaded();
    data.clans = <SubClan>[];
    data.events = <Map<String, dynamic>>[];
    await data.replacePersons(<String, Person>{
      'me': _person(
        id: 'me',
        name: 'رضا',
        fatherId: 'father',
        motherId: 'mother',
      ),
      'father': _person(
        id: 'father',
        name: 'حسن',
        fatherId: 'grandfather',
      ),
      'mother': _person(id: 'mother', name: 'فاطمه', gender: 'Female'),
      'grandfather': _person(id: 'grandfather', name: 'علی'),
      'unrelated': _person(id: 'unrelated', name: 'فرد پنهان'),
    });
    scope = TreeScope(rootId: 'me', data: data);
  });

  test('registered route displays stored parent relationships', () {
    final progress = TreeProgress();
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'f',
      personId: 'father',
      prefill: 'حسن',
      depth: 1,
      step: 'father',
    );
    progress.queue.add(task);

    final path = TreeLineageBuilder(
      data: data,
      progress: progress,
      scope: scope,
      rootId: 'me',
    ).forTask(
      task,
      step: 'father',
      occupant: data.byId('father'),
      knownParent: data.byId('grandfather'),
    );

    expect(path.first, contains('رضا'));
    expect(path, contains('پدرِ رضا: حسن'));
    expect(path.last, 'پدرِ حسن: علی (در انتظار تأیید)');
  });

  test('a rejected ancestor is replaced by the typed draft in its route', () {
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'f',
      depth: 1,
      step: 'name',
    )..aux['rejectedTreePersonId'] = 'father';

    final path = TreeLineageBuilder(
      data: data,
      progress: TreeProgress()..queue.add(task),
      scope: scope,
      rootId: 'me',
    ).forTask(
      task,
      step: 'name',
      occupant: data.byId('father'),
      pendingName: 'محمود تازه',
    );

    expect(path.last, 'پدرِ رضا: محمود تازه (پیش‌نویس؛ در انتظار ثبت)');
    expect(path.join(' '), isNot(contains('حسن')),
        reason: 'فردی که کاربر صریحاً رد کرده نباید پاسخِ مسیر باقی بماند');
  });

  test('a rejected parent is not shown as a pending confirmation', () {
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'f',
      personId: 'father',
      prefill: 'حسن',
      depth: 1,
      step: 'father',
    )..aux['rejected_father'] = 'grandfather';

    final path = TreeLineageBuilder(
      data: data,
      progress: TreeProgress()..queue.add(task),
      scope: scope,
      rootId: 'me',
    ).forTask(
      task,
      step: 'father',
      occupant: data.byId('father'),
      knownParent: data.byId('grandfather'),
      pendingParentName: 'محمود تازه',
    );

    expect(path.last, 'پدرِ حسن: محمود تازه (در انتظار ثبت)');
    expect(path.last, isNot(contains('علی')),
        reason: 'والد ردشده نباید در مسیر جاری تأییدشده جلوه کند');
  });

  test('accepted local relation is marked as proposed, not recorded', () {
    final progress = TreeProgress();
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'f',
      depth: 1,
      step: 'alive',
    )..name = 'حمید';
    progress.queue.add(task);

    final path = TreeLineageBuilder(
      data: data,
      progress: progress,
      scope: scope,
      rootId: 'me',
    ).forTask(task, step: 'alive');

    expect(path, hasLength(2));
    expect(path.last, 'پدرِ رضا: حمید (پیشنهادی · در انتظار بررسی)');
    expect(data.byId('me')!.fatherId, 'father',
        reason: 'ساخت مسیر نباید دادهٔ اصلی را تغییر دهد');
  });

  test('an unsubmitted name is shown as a pending relationship', () {
    final progress = TreeProgress();
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'maternal',
      slotAnchor: 'me',
      slotField: 'm',
      depth: 1,
      step: 'name',
    );

    final path = TreeLineageBuilder(
      data: data,
      progress: progress,
      scope: scope,
      rootId: 'me',
    ).forTask(task, step: 'name', pendingName: 'مهین');

    expect(path.last, 'مادرِ رضا: مهین (پیش‌نویس؛ در انتظار ثبت)');
  });

  test('unrelated or private records never enter the displayed route', () {
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'unrelated',
      slotField: 'f',
      depth: 1,
      step: 'name',
    );
    final path = TreeLineageBuilder(
      data: data,
      progress: TreeProgress(),
      scope: scope,
      rootId: 'me',
    ).forTask(task, step: 'name');

    expect(path.join(' '), isNot(contains('فرد پنهان')));
  });
}
