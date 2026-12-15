import 'package:flutter_test/flutter_test.dart';
import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/tree_scope.dart';
import 'package:bagzadeh_baneh/tree_store.dart';

Person person({
  required String id,
  String fatherId = '',
  String motherId = '',
  String partnerId = '',
}) =>
    Person(
      id: id,
      name: 'فرد $id',
      given: id,
      surnameNow: '',
      surnameAtBirth: '',
      nickname: '',
      gender: 'Male',
      deceased: true,
      fatherId: fatherId,
      motherId: motherId,
      partnerId: partnerId,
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
    data.clans = [];
    data.events = [];
    final people = <String, Person>{};
    for (var i = 0; i <= 6; i++) {
      final id = 'p$i';
      people[id] = person(
        id: id,
        fatherId: i < 6 ? 'p${i + 1}' : '',
      );
    }
    // A side-branch relative at degree four and that person's spouse at five.
    people['side4'] = person(id: 'side4', fatherId: 'p3', partnerId: 'side5');
    people['side5'] = person(id: 'side5', partnerId: 'side4');
    await data.replacePersons(people);
    scope = TreeScope(rootId: 'p0', data: data);
  });

  test('normal visibility stops after degree four', () {
    expect(scope.canSee('p4'), isTrue);
    expect(scope.canSeeDetails('p4'), isTrue);
    expect(scope.canSee('side4'), isTrue);
    expect(scope.canSeeDetails('side4'), isTrue);
    expect(scope.canSee('side5'), isFalse);
    expect(scope.canSeeDetails('side5'), isFalse);
  });

  test('direct ancestors can continue name-only beyond four', () {
    expect(scope.isDirectAncestor('p5'), isTrue);
    expect(scope.canSee('p5'), isTrue);
    expect(scope.canSeeDetails('p5'), isFalse);
    expect(scope.canAddParent('p5'), isTrue);
    expect(scope.canAddSibling('p5'), isFalse);

    final ancestorTask = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'p5',
      slotField: 'f',
      depth: 6,
    )..aux['scopeDegree'] = '6';
    ancestorTask.aux['ancestorLine'] = '1';
    final steps = scope.permittedSteps(ancestorTask);
    expect(steps, containsAll(<String>['name', 'father', 'mother']));
    expect(steps, isNot(contains('alive')));
    expect(steps, isNot(contains('siblings')));
  });

  test('degree-four side branch cannot expand children or siblings', () {
    expect(scope.canAddChild('side4'), isFalse);
    expect(scope.canAddSibling('side4'), isFalse);
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'side4',
      slotField: 'f',
      depth: 5,
    )..aux['scopeDegree'] = '5';
    expect(scope.canInterview(task), isFalse);
  });
}
