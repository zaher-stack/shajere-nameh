// کارت پروفایل در صفحهٔ خانه باید واضح کلیک‌خور باشد:
// دکمهٔ «پروفایل»، راهنمای «برای مشاهدهٔ کامل پروفایل ضربه بزنید» و حاشیهٔ رنگی.
import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/main.dart';
import 'package:bagzadeh_baneh/session.dart';
import 'package:bagzadeh_baneh/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Person _person(String id) => Person(
      id: id,
      name: 'رضا احمدی',
      given: 'رضا',
      surnameNow: '',
      surnameAtBirth: 'دارینه',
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

  testWidgets('کارت پروفایل خانه راهنما و دکمهٔ پروفایل دارد',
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('برای مشاهدهٔ کامل پروفایل ضربه بزنید'), findsOneWidget,
        reason: 'راهنمای کلیک باید روی کارت پروفایل باشد');
    expect(find.text('پروفایل'), findsOneWidget,
        reason: 'دکمهٔ پروفایل باید روی کارت باشد');
    expect(find.text('رضا احمدی'), findsOneWidget);
  });
}
