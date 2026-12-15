import 'package:bagzadeh_baneh/data.dart';
import 'package:flutter_test/flutter_test.dart';

Person _person({
  required String id,
  String fatherId = '',
  String motherId = '',
  String partnerId = '',
}) =>
    Person(
      id: id,
      name: id,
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
  setUp(() async {
    data = AppData.instance;
    data.ensureLoaded();
    data.clans = <SubClan>[];
    data.events = <Map<String, dynamic>>[];
    await data.replacePersons(<String, Person>{
      'father': _person(id: 'father'),
      'mother': _person(id: 'mother'),
      'other-father': _person(id: 'other-father'),
      'other-mother': _person(id: 'other-mother'),
      'child': _person(id: 'child', fatherId: 'father', motherId: 'mother'),
      'half-sibling': _person(
        id: 'half-sibling',
        fatherId: 'father',
        motherId: 'other-mother',
      ),
      'unrelated': _person(
        id: 'unrelated',
        fatherId: 'other-father',
        motherId: 'other-mother',
      ),
      // The link is intentionally one-sided in the stored data.
      'partner': _person(id: 'partner', partnerId: 'child'),
    });
  });

  test('parent links come from the child parent IDs only', () {
    expect(data.isParentOf('father', 'child'), isTrue);
    expect(data.isParentOf('mother', 'child'), isTrue);
    expect(data.isParentOf('other-father', 'child'), isFalse);
    expect(data.isParentOf('father', 'unrelated'), isFalse);
  });

  test('sibling links require at least one shared recorded parent', () {
    expect(data.sharedParentIds('child', 'half-sibling'), <String>['father']);
    expect(data.areSiblings('child', 'half-sibling'), isTrue);
    expect(data.areSiblings('child', 'unrelated'), isFalse);
  });

  test('one-sided spouse data is still a symmetric relationship', () {
    expect(data.arePartners('child', 'partner'), isTrue);
    expect(data.partnerIdOf('child'), 'partner');
    expect(data.partnerIdOf('partner'), 'child');
  });
}
