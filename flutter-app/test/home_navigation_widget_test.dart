import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/main.dart';
import 'package:bagzadeh_baneh/screens/chat_screen.dart';
import 'package:bagzadeh_baneh/screens/search_screen.dart';
import 'package:bagzadeh_baneh/session.dart';
import 'package:bagzadeh_baneh/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Person _person(String id) => Person(
      id: id,
      name: 'عضو آزمون',
      given: 'عضو',
      surnameNow: '',
      surnameAtBirth: '',
      nickname: '',
      gender: 'Male',
      deceased: false,
      fatherId: '',
      motherId: '',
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

  testWidgets('tapping home family search opens SearchScreen, not ChatScreen',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'unlocked': true,
      'my_id': 'me',
    });
    Session.reset();
    Session.myId = 'me';
    final data = AppData.instance;
    data.ensureLoaded();
    data.clans = <SubClan>[];
    data.events = <Map<String, dynamic>>[];
    await tester.runAsync(() async {
      await data.replacePersons(<String, Person>{'me': _person('me')});
    });

    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: const HomeShell(),
    ));
    // Do not wait for the home update pill's network spinner to settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final familySearch = find.text('جستجوی خانواده');
    await tester.ensureVisible(familySearch);
    await tester.tap(familySearch);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(SearchScreen), findsOneWidget);
    expect(find.byType(ChatScreen), findsNothing);
    expect(find.text('🔍 جستجو در شجره'), findsOneWidget);
  });
}
