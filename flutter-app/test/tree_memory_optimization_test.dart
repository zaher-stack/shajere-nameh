import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/search/search_options.dart';
import 'package:flutter_test/flutter_test.dart';

Person _p(
  String id,
  String name, {
  String fatherId = '',
  String motherId = '',
  String partnerId = '',
  String gender = 'Male',
  String birthYear = '',
  String birthPlace = '',
  String surnameNow = '',
  String bio = '',
  int? importRd,
}) =>
    Person(
      id: id,
      name: name,
      given: name.split(' ').first,
      surnameNow: surnameNow,
      surnameAtBirth: '',
      nickname: '',
      gender: gender,
      deceased: true,
      fatherId: fatherId,
      motherId: motherId,
      partnerId: partnerId,
      partnerName: '',
      birthYear: birthYear,
      birthPlace: birthPlace,
      bio: bio,
      mobile: '',
      address: '',
      profession: '',
      importRd: importRd,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('compact Int32List index skips single-char boilerplate keys yet matches accurately',
      () async {
    final data = AppData.instance;
    data.ensureLoaded();
    data.clans = <SubClan>[];
    data.events = <Map<String, dynamic>>[];

    final people = <String, Person>{
      'START': _p('START', 'میر محمد خان', birthPlace: 'بانه'),
      'DTLAJ': _p('DTLAJ', 'سلیمان بگ', fatherId: 'START', birthPlace: 'بانه'),
      'A1': _p('A1', 'حسین بگ چمپاراو', fatherId: 'DTLAJ', birthPlace: 'چمپاراو'),
      'A2': _p('A2', 'احمد بگ', fatherId: 'A1', birthPlace: 'بانه', surnameNow: 'احمدی'),
      'W1': _p('W1', 'سارا احمدی', fatherId: 'A1', gender: 'Female', birthPlace: 'سنندج'),
      'Z1': _p('Z1', 'ژاله کردستانی', fatherId: 'A2', gender: 'Female', birthPlace: 'سقز'),
      'L1': _p('L1', 'Éva Karimi', bio: 'engineer'),
    };
    await data.replacePersons(people);

    final stats = data.searchIndexStats;
    expect(stats['persons'], people.length);
    expect(stats['indexEntries'], people.length);
    expect(stats['postingKeys']!, greaterThan(0));
    expect(stats['postingEntries']!, greaterThan(0));

    // Exact multi-word allWords search via Int32List sorted intersection
    final exactSelf = data.searchAdvanced(
      'احمد بگ',
      options: const SearchOptions.namesOnly(),
      includeRelatedNames: false,
      canSearchSensitive: (_) => true,
    );
    expect(exactSelf.map((e) => e.id).toList(), ['A2']);

    // Default includeRelatedNames=true still matches via father's name
    final withRelatives = data.searchAdvanced(
      'احمد بگ',
      options: const SearchOptions.namesOnly(),
      canSearchSensitive: (_) => true,
    );
    expect(withRelatives.map((e) => e.id).toSet(), containsAll({'A2', 'W1', 'Z1'}));

    // anyWord union search across different branches
    final union = data.searchAdvanced(
      'ژاله سنندج',
      options: const SearchOptions(
        names: true,
        years: false,
        places: true,
        contact: false,
        biography: false,
        matchMode: SearchMatchMode.anyWord,
      ),
      canSearchSensitive: (_) => true,
    );
    expect(union.map((e) => e.id).toSet(), containsAll({'Z1', 'W1'}));

    // Single boilerplate character still matches masked visible label when details hidden
    final masked = data.searchAdvanced(
      'ب',
      options: const SearchOptions.namesOnly(),
      canSearchSensitive: (_) => false,
      visibleNameFields: (p) =>
          p.id == 'W1' ? const <String>['بانوی خانواده'] : <String>[p.displayName],
    );
    expect(masked.map((e) => e.id), contains('W1'));

    // Single boilerplate char combined with specific word in allWords mode (own name only)
    final combo = data.searchAdvanced(
      'ب ژاله',
      options: const SearchOptions.namesOnly(),
      includeRelatedNames: false,
      canSearchSensitive: (_) => true,
    );
    expect(combo.map((e) => e.id), isNot(contains('Z1')));

    // Single boilerplate char combined with specific word via father's name ('احمد بگ')
    final comboRel = data.searchAdvanced(
      'ب ژاله',
      options: const SearchOptions.namesOnly(),
      canSearchSensitive: (_) => true,
    );
    expect(comboRel.map((e) => e.id), contains('Z1'));

    // Strict case/diacritics read raw fields directly from Person (no redundant map copy)
    final strictHit = data.searchAdvanced(
      'Éva',
      options: const SearchOptions(
        names: true,
        years: false,
        places: false,
        contact: false,
        biography: false,
        ignoreCase: false,
        ignoreDiacriticsAndSymbols: false,
      ),
      canSearchSensitive: (_) => true,
    );
    expect(strictHit.map((e) => e.id), contains('L1'));

    final strictMiss = data.searchAdvanced(
      'eva',
      options: const SearchOptions(
        names: true,
        years: false,
        places: false,
        contact: false,
        biography: false,
        ignoreCase: false,
        ignoreDiacriticsAndSymbols: false,
      ),
      canSearchSensitive: (_) => true,
    );
    expect(strictMiss.map((e) => e.id), isNot(contains('L1')));

    // Non-boilerplate rare single char ('ژ') matches directly via Int32List posting
    final rare = data.searchAdvanced(
      'ژ',
      options: const SearchOptions.namesOnly(),
      canSearchSensitive: (_) => true,
    );
    expect(rare.map((e) => e.id), contains('Z1'));
  });

  test('O(n) cursor BFS produces exact distances, counts, and handles cycles safely',
      () async {
    final data = AppData.instance;
    data.ensureLoaded();
    data.clans = <SubClan>[];
    data.events = <Map<String, dynamic>>[];

    final people = <String, Person>{
      'START': _p('START', 'ریشه'),
      'C1': _p('C1', 'نسل یک', fatherId: 'START'),
      'C2': _p('C2', 'نسل دو', fatherId: 'C1'),
      'C3': _p('C3', 'نسل سه', fatherId: 'C2'),
      'C4': _p('C4', 'مادر-فرزند', motherId: 'C2', gender: 'Female'),
      // Cycle disconnected from START must never infinite-loop
      'CYC1': _p('CYC1', 'چرخه ۱', fatherId: 'CYC2'),
      'CYC2': _p('CYC2', 'چرخه ۲', fatherId: 'CYC1'),
      // importRd preserved across replacePersons
      'VER': _p('VER', 'تأییدشده', importRd: 4),
    };
    await data.replacePersons(people);

    final dist = AppData.rdMapPure(people);
    expect(dist['START'], 0);
    expect(dist['C1'], 1);
    expect(dist['C2'], 2);
    expect(dist['C3'], 3);
    expect(dist.containsKey('C4'), isFalse); // paternal line only
    expect(dist.containsKey('CYC1'), isFalse);
    expect(data.bloodDescCount, 4);
    expect(data.byId('VER')?.importRd, 4);

    // bloodCount / subtreeIds follow both paternal and maternal children
    expect(data.bloodCount('START'), 5);
    expect(data.subtreeIds('C2'), {'C2', 'C3', 'C4'});
    expect(data.bloodCount('CYC1'), 2);
  });
}
