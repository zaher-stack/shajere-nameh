import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/tree_match.dart';
import 'package:flutter_test/flutter_test.dart';

Person _person({
  required String id,
  required String name,
  String fatherId = '',
  String motherId = '',
  String partnerId = '',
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
  late TreeMatcher matcher;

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
      'father': _person(id: 'father', name: 'ظاهر احمدی'),
      'mother': _person(
        id: 'mother',
        name: 'فاطمه',
        gender: 'Female',
      ),
      'empty-anchor': _person(id: 'empty-anchor', name: 'فرد بدون والد'),
      'female-candidate': _person(
        id: 'female-candidate',
        name: 'شیرین',
        gender: 'Female',
      ),
      'male-candidate': _person(id: 'male-candidate', name: 'آزاد'),
      'cycle-anchor': _person(id: 'cycle-anchor', name: 'ریشهٔ چرخه'),
      'unrelated-branch': _person(
        id: 'unrelated-branch',
        name: 'شاخهٔ پدری دیگر',
      ),
      'father-branch': _person(
        id: 'father-branch',
        name: 'پدرِ شاخه',
        fatherId: 'unrelated-branch',
      ),
      'mother-branch': _person(
        id: 'mother-branch',
        name: 'مادرِ شاخه',
        motherId: 'cycle-anchor',
        gender: 'Female',
      ),
      'cycle-candidate': _person(
        id: 'cycle-candidate',
        name: 'نامزد چرخه',
        fatherId: 'father-branch',
        motherId: 'mother-branch',
      ),
    });
    matcher = TreeMatcher(data);
  });

  test('Persian and Arabic spelling variants normalize before matching', () {
    expect(normName('علي   كاظم'), 'علی کاظم');
    expect(nameSimilarity('علي كاظم', 'علی کاظم'), 1);
  });

  test('an occupied slot distinguishes confirmation from discrepancy', () {
    final anchor = data.byId('me')!;
    final confirmed = matcher.matchSlot(
      anchor: anchor,
      field: 'f',
      entered: 'ظاهر احمدی',
    );
    expect(confirmed.kind, 'confirmed');
    expect(confirmed.occupantId, 'father');

    final mismatch = matcher.matchSlot(
      anchor: anchor,
      field: 'f',
      entered: 'سوران تازه‌نام',
    );
    expect(mismatch.kind, 'mismatch');
    expect(mismatch.occupantId, 'father');
    expect(mismatch.occupantName, 'ظاهر احمدی');
  });

  test('candidate filters normalize stored Female and Male role values', () {
    final anchor = data.byId('empty-anchor')!;
    final femaleAsFather = matcher.matchSlot(
      anchor: anchor,
      field: 'f',
      entered: 'شیرین',
    );
    expect(femaleAsFather.candidateIds, isNot(contains('female-candidate')));

    final femaleAsMother = matcher.matchSlot(
      anchor: anchor,
      field: 'm',
      entered: 'شیرین',
    );
    expect(femaleAsMother.candidateIds, contains('female-candidate'));

    final maleAsMother = matcher.matchSlot(
      anchor: anchor,
      field: 'm',
      entered: 'آزاد',
    );
    expect(maleAsMother.candidateIds, isNot(contains('male-candidate')));
  });

  test('gender consistency note uses the dataset Male/Female values', () {
    final result = matcher.matchPerson(
      occupant: data.byId('mother'),
      entered: 'فاطمه',
      field: 'f',
      anchor: data.byId('me'),
    );

    expect(result.kind, 'confirmed');
    expect(
      result.notes.any((note) =>
          note.contains('جنسیت این شخص در شجره «زن»') &&
          note.contains('این نقش مرد می‌خواهد')),
      isTrue,
    );
  });

  test('cycle check searches both maternal and paternal ancestor branches', () {
    final result = matcher.matchSlot(
      anchor: data.byId('cycle-anchor'),
      field: 'f',
      entered: 'نامزد چرخه',
    );

    expect(result.candidateIds, contains('cycle-candidate'));
    expect(
      result.notes.any((note) => note.contains('در نسل پایین‌تر')),
      isTrue,
      reason: 'والدِ نامزد در شاخهٔ مادری به فردِ مبنا می‌رسد',
    );
  });
}
