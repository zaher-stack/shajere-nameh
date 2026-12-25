import 'package:bagzadeh_baneh/channels.dart';
import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/privacy.dart';
import 'package:bagzadeh_baneh/search/search_options.dart';
import 'package:bagzadeh_baneh/security_settings.dart';
import 'package:bagzadeh_baneh/tree_scope.dart';
import 'package:flutter_test/flutter_test.dart';

Person _person({
  required String id,
  required String name,
  String given = '',
  String surnameNow = '',
  String surnameAtBirth = '',
  String nickname = '',
  String gender = 'Male',
  bool deceased = true,
  String fatherId = '',
  String motherId = '',
  String partnerId = '',
  String partnerName = '',
  String birthYear = '',
  String birthPlace = '',
  String bio = '',
  String mobile = '',
  String address = '',
  String profession = '',
}) =>
    Person(
      id: id,
      name: name,
      given: given.isEmpty ? name : given,
      surnameNow: surnameNow,
      surnameAtBirth: surnameAtBirth,
      nickname: nickname,
      gender: gender,
      deceased: deceased,
      fatherId: fatherId,
      motherId: motherId,
      partnerId: partnerId,
      partnerName: partnerName,
      birthYear: birthYear,
      birthPlace: birthPlace,
      bio: bio,
      mobile: mobile,
      address: address,
      profession: profession,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppData data;

  setUp(() async {
    data = AppData.instance;
    data.ensureLoaded();
    data.clans = <SubClan>[];
    data.events = <Map<String, dynamic>>[];
    ChannelRegistry.channels = <ChannelDef>[];
    ChannelRegistry.loadedOnce = false;
    await data.replacePersons(<String, Person>{
      'root': _person(id: 'root', name: 'کاربر'),
      'catalogue': _person(
        id: 'catalogue',
        name: 'مرد گمنام',
        given: 'کامران',
        surnameNow: 'مهرگان',
        surnameAtBirth: 'میران',
        nickname: 'کامو',
        birthYear: '۱۳۶۵',
        birthPlace: 'سقز',
        address: 'بیجار',
        mobile: '۰۹۱۲-۳۴۵-۶۷۸۹',
        bio: 'استاد تاریخ و نویسنده',
        profession: 'معلم',
      ),
      'exact-name': _person(id: 'exact-name', name: 'نادر صالح'),
      'near-name': _person(id: 'near-name', name: 'نادر صالحی'),
      'latin-name': _person(id: 'latin-name', name: 'Éva Smith'),
      'close-private': _person(
        id: 'close-private',
        name: 'نزدیک',
        fatherId: 'root',
        bio: 'شرح خصوصی قابل جستجو',
      ),
      'child-1': _person(id: 'child-1', name: 'نسل یک', fatherId: 'root'),
      'child-2': _person(id: 'child-2', name: 'نسل دو', fatherId: 'child-1'),
      'child-3': _person(id: 'child-3', name: 'نسل سه', fatherId: 'child-2'),
      'child-4': _person(id: 'child-4', name: 'نسل چهار', fatherId: 'child-3'),
      'far-private': _person(
        id: 'far-private',
        name: 'دور',
        fatherId: 'child-4',
        birthPlace: 'رازآباد',
        bio: 'یادداشت محرمانه',
      ),
      'hidden-woman': _person(
        id: 'hidden-woman',
        name: 'نازنین مرموز',
        gender: 'Female',
        deceased: false,
        surnameAtBirth: 'خانواده',
        bio: 'زندگینامه محرمانه',
      ),
    });
  });

  test(
      'normalizes Persian/Arabic letters, diacritics, Latin accents and digits',
      () {
    expect(normalizeSearchText('عَلِي كَاظِم ۱۴۰۳'), 'علی کاظم 1403');
    expect(normalizeSearchText('عـلي'), 'علی');
    expect(normalizeSearchText('Café Änne'), 'cafe anne');
    expect(
      normalizeSearchText(
        'Café',
        ignoreCase: false,
        ignoreDiacriticsAndSymbols: false,
      ),
      'Café',
    );
  });

  test('searches names, years, places, formatted contact, biography and job',
      () {
    final allPrivateFields = <String>{'catalogue'};
    bool canSee(Person person) => allPrivateFields.contains(person.id);

    List<String> search(String query, SearchOptions options) => data
        .searchAdvanced(
          query,
          options: options,
          canSearchSensitive: canSee,
        )
        .map((person) => person.id)
        .toList();

    expect(
      search(
        'کامو',
        const SearchOptions(
          names: true,
          years: false,
          places: false,
          contact: false,
          biography: false,
        ),
      ),
      contains('catalogue'),
    );
    for (final nameVariant in <String>['کامران', 'مهرگان', 'میران']) {
      expect(
        search(
          nameVariant,
          const SearchOptions(
            names: true,
            years: false,
            places: false,
            contact: false,
            biography: false,
          ),
        ),
        contains('catalogue'),
      );
    }
    expect(
      search(
        '1365',
        const SearchOptions(
          names: false,
          years: true,
          places: false,
          contact: false,
          biography: false,
        ),
      ),
      contains('catalogue'),
    );
    expect(
      search(
        'سقز',
        const SearchOptions(
          names: false,
          years: false,
          places: true,
          contact: false,
          biography: false,
        ),
      ),
      contains('catalogue'),
    );
    expect(
      search(
        'بیجار',
        const SearchOptions(
          names: false,
          years: false,
          places: true,
          contact: false,
          biography: false,
        ),
      ),
      contains('catalogue'),
    );
    expect(
      search(
        '09123456789',
        const SearchOptions(
          names: false,
          years: false,
          places: false,
          contact: true,
          biography: false,
        ),
      ),
      contains('catalogue'),
    );
    expect(
      search(
        'نویسنده',
        const SearchOptions(
          names: false,
          years: false,
          places: false,
          contact: false,
          biography: true,
        ),
      ),
      contains('catalogue'),
    );
    expect(
      search(
        'معلم',
        const SearchOptions(
          names: false,
          years: false,
          places: false,
          contact: false,
          biography: true,
        ),
      ),
      contains('catalogue'),
    );
  });

  test('case and diacritic switches control matching strictness', () {
    final permissive = data.searchAdvanced(
      'eva',
      options: const SearchOptions.namesOnly(),
      canSearchSensitive: (_) => true,
    );
    expect(permissive.map((person) => person.id), contains('latin-name'));

    final strictDiacritics = data.searchAdvanced(
      'eva',
      options: const SearchOptions(
        names: true,
        years: false,
        places: false,
        contact: false,
        biography: false,
        ignoreDiacriticsAndSymbols: false,
      ),
      canSearchSensitive: (_) => true,
    );
    expect(strictDiacritics.map((person) => person.id),
        isNot(contains('latin-name')));

    final strictCase = data.searchAdvanced(
      'éva',
      options: const SearchOptions(
        names: true,
        years: false,
        places: false,
        contact: false,
        biography: false,
        ignoreCase: false,
      ),
      canSearchSensitive: (_) => true,
    );
    expect(
        strictCase.map((person) => person.id), isNot(contains('latin-name')));
  });

  test('exact full-name matches rank above a partial surname match', () {
    final results = data.searchAdvanced(
      'نادر صالح',
      options: const SearchOptions.namesOnly(),
      canSearchSensitive: (_) => true,
    );

    expect(results.take(2).map((person) => person.id),
        ['exact-name', 'near-name']);
  });

  test('all-words is strict while any-word can return partial matches', () {
    expect(
      data.searchAdvanced(
        'کامران واژه‌ناموجود',
        options: const SearchOptions.namesOnly(),
        canSearchSensitive: (_) => true,
      ),
      isEmpty,
    );
    expect(
      data
          .searchAdvanced(
            'کامران واژه‌ناموجود',
            options: const SearchOptions(
              names: true,
              years: false,
              places: false,
              contact: false,
              biography: false,
              matchMode: SearchMatchMode.anyWord,
            ),
            canSearchSensitive: (_) => true,
          )
          .map((person) => person.id),
      contains('catalogue'),
    );
  });

  test('search detail access matches the full-visibility privacy policy', () {
    final privacy = PersonSearchPrivacy(myId: 'root');
    for (final person in data.persons.values) {
      expect(
        privacy.canSearchDetails(person),
        canViewFull(person, 'root', false),
        reason: 'search access should match canViewFull for ${person.id}',
      );
    }

    final adminPrivacy = PersonSearchPrivacy(myId: 'missing', isAdmin: true);
    for (final person in data.persons.values) {
      expect(adminPrivacy.canSearchDetails(person),
          canViewFull(person, 'missing', true));
    }

    ChannelRegistry.channels = <ChannelDef>[
      ChannelDef(
        id: 'test-council',
        name: 'test council',
        anchorId: 'far-private',
        councilId: 'root',
      ),
    ];
    final councilPrivacy = PersonSearchPrivacy(myId: 'root');
    final far = data.byId('far-private')!;
    expect(councilPrivacy.canSearchDetails(far), isTrue,
        reason: 'council scope is an explicit full-detail grant');
    for (final person in data.persons.values) {
      expect(
        councilPrivacy.canSearchDetails(person),
        canViewFull(person, 'root', false),
        reason:
            'council search access should match canViewFull for ${person.id}',
      );
    }
  });

  test('sensitive categories follow the four-degree privacy boundary', () {
    final s = SecuritySettings.I;
    final saved = <String, dynamic>{
      'mode': s.mode,
      'degree': s.degree,
      'clo': s.contactLimitOn,
      'cd': s.contactDegree,
      't': s.t,
    };
    // مرز درجهٔ ۴ در حالت کلاسیک «همه» (زن و مرد)
    s.apply({'mode': 'all', 'degree': 4, 'clo': true, 'cd': 4, 't': 1});
    final privacy = PersonSearchPrivacy(myId: 'root');
    final close = data.byId('close-private')!;
    final far = data.byId('far-private')!;
    expect(privacy.canSearchDetails(close), isTrue);
    expect(privacy.canSearchDetails(far), isFalse);

    final options = const SearchOptions(
      names: false,
      years: false,
      places: true,
      contact: false,
      biography: true,
    );
    final results = data.searchAdvanced(
      'رازآباد',
      options: options,
      canSearchSensitive: privacy.canSearchDetails,
      visibleNameFields: privacy.publicNameFields,
    );
    expect(results, isEmpty);

    expect(
      data
          .searchAdvanced(
            'شرح خصوصی',
            options: options,
            canSearchSensitive: privacy.canSearchDetails,
            visibleNameFields: privacy.publicNameFields,
          )
          .map((person) => person.id),
      contains('close-private'),
    );

    // حالت پیش‌فرض «فقط خانم‌ها»: مردِ دور آزاد است و جستجوی جزئیاتش مجاز
    // (دسترسی‌ها هنگام ساخت PersonSearchPrivacy محاسبه می‌شوند)
    s.apply({'mode': 'women', 'degree': 4, 'clo': true, 'cd': 4, 't': 1});
    final womenPrivacy = PersonSearchPrivacy(myId: 'root');
    expect(womenPrivacy.canSearchDetails(far), isTrue,
        reason: 'in women-only mode men are not degree-limited');
    expect(womenPrivacy.canSearchDetails(close), isTrue);
    s.apply(saved);
  });

  test(
      'tree-scope search keeps name-only ancestors and hides out-of-scope fields',
      () async {
    await data.replacePersons(<String, Person>{
      'root': _person(id: 'root', name: 'ریشه', fatherId: 'ancestor-1'),
      'ancestor-1':
          _person(id: 'ancestor-1', name: 'نیای یک', fatherId: 'ancestor-2'),
      'ancestor-2':
          _person(id: 'ancestor-2', name: 'نیای دو', fatherId: 'ancestor-3'),
      'ancestor-3':
          _person(id: 'ancestor-3', name: 'نیای سه', fatherId: 'ancestor-4'),
      'ancestor-4':
          _person(id: 'ancestor-4', name: 'نیای چهار', fatherId: 'ancestor-5'),
      'ancestor-5': _person(
        id: 'ancestor-5',
        name: 'نیای دوردست',
        birthPlace: 'رازآباد',
        bio: 'یادداشت خصوصی',
      ),
      'outside': _person(id: 'outside', name: 'شخص بیرون از محدوده'),
    });
    final scope = TreeScope(rootId: 'root', data: data);
    final distantAncestor = data.byId('ancestor-5')!;
    expect(scope.canSeePerson(distantAncestor), isTrue);
    expect(scope.canSeeDetails(distantAncestor.id), isFalse);
    expect(scope.canSeePerson(data.byId('outside')!), isFalse);

    final hiddenDetailMatches = data.searchAdvanced(
      'رازآباد',
      options: const SearchOptions(
        names: false,
        years: false,
        places: true,
        contact: false,
        biography: true,
      ),
      personFilter: scope.canSeePerson,
      canSearchSensitive: (person) => scope.canSeeDetails(person.id),
      visibleNameFields: (person) => <String>[scope.nameFor(person)],
      includeRelatedNames: false,
    );
    expect(hiddenDetailMatches, isEmpty);

    final visibleNameMatches = data.searchAdvanced(
      'نیای دوردست',
      options: const SearchOptions.namesOnly(),
      personFilter: scope.canSeePerson,
      canSearchSensitive: (person) => scope.canSeeDetails(person.id),
      visibleNameFields: (person) => <String>[scope.nameFor(person)],
      includeRelatedNames: false,
    );
    expect(
        visibleNameMatches.map((person) => person.id), contains('ancestor-5'));
    expect(
      data.searchAdvanced(
        'شخص بیرون از محدوده',
        options: const SearchOptions.namesOnly(),
        personFilter: scope.canSeePerson,
        canSearchSensitive: (person) => scope.canSeeDetails(person.id),
        visibleNameFields: (person) => <String>[scope.nameFor(person)],
        includeRelatedNames: false,
      ),
      isEmpty,
    );
  });

  test('a hidden name cannot be discovered through public name search', () {
    final privacy = PersonSearchPrivacy(myId: 'root');
    final hidden = data.byId('hidden-woman')!;
    // Under strict living-modern-women privacy, hidden women expose NO name (not even masked).
    expect(privacy.isVisible(hidden), isFalse);
    expect(privacy.publicNameFields(hidden), isEmpty);

    expect(
      data.searchAdvanced(
        'نازنین مرموز',
        options: const SearchOptions.namesOnly(),
        canSearchSensitive: privacy.canSearchDetails,
        visibleNameFields: privacy.publicNameFields,
      ),
      isEmpty,
    );
    expect(
      data
          .searchAdvanced(
            'نازنین مرموز',
            options: const SearchOptions.namesOnly(),
            canSearchSensitive: (_) => true,
          )
          .map((person) => person.id),
      contains('hidden-woman'),
    );
  });
}
