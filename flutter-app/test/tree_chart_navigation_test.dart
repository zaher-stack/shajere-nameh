import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/session.dart';
import 'package:bagzadeh_baneh/theme.dart';
import 'package:bagzadeh_baneh/tree_chart_screen.dart';
import 'package:bagzadeh_baneh/tree_screen.dart';
import 'package:bagzadeh_baneh/tree_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

Future<void> _prepare(WidgetTester tester, Map<String, Person> people) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  Session.reset();
  Session.myId = 'me';
  TreeStore.reportSender = (channel, payload) async => false;
  final data = AppData.instance;
  data.ensureLoaded();
  data.clans = <SubClan>[];
  data.events = <Map<String, dynamic>>[];
  await tester.runAsync(() async {
    await data.replacePersons(people);
    await TreeStore.reset();
    await TreeStore.load();
  });
}

Map<String, Person> _family({bool motherKnown = true}) => <String, Person>{
      'me': _person(
        id: 'me',
        name: 'Me Root',
        fatherId: 'dad',
        motherId: motherKnown ? 'mom' : '',
        partnerId: 'spouse',
      ),
      'dad': _person(id: 'dad', name: 'Dad', partnerId: 'mom'),
      'mom': _person(
        id: 'mom',
        name: 'Mom',
        partnerId: 'dad',
        gender: 'Female',
      ),
      'spouse': _person(id: 'spouse', name: 'Spouse', partnerId: 'me'),
      'sibling': _person(
        id: 'sibling',
        name: 'Sibling',
        fatherId: 'dad',
        motherId: 'mom',
      ),
    };

Future<void> _openMaternalSlot(WidgetTester tester) async {
  await tester.drag(find.byType(InteractiveViewer), const Offset(0, 120));
  await tester.pumpAndSettle();
  await tester.tap(find.text('جایگاه مادر').first);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('layout keeps the focus person beside their spouse',
      (tester) async {
    await _prepare(tester, _family());
    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: const TreeChartScreen(),
    ));
    await tester.pumpAndSettle();

    final chart = find.byType(InteractiveViewer);
    final root = find.descendant(of: chart, matching: find.text('Me Root'));
    final spouse = find.descendant(of: chart, matching: find.text('Spouse'));
    expect(root, findsOneWidget);
    expect(spouse, findsOneWidget);
    expect(
      (tester.getCenter(root).dx - tester.getCenter(spouse).dx).abs(),
      lessThan(240),
      reason: 'همسر باید کنار فردِ مبنا باشد و نه پشت گروه خواهر/برادرها',
    );
  });

  testWidgets('chart can defer and resume a branch at its saved step',
      (tester) async {
    await _prepare(tester, _family(motherKnown: false));
    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: const TreeChartScreen(),
    ));
    await tester.pumpAndSettle();
    await _openMaternalSlot(tester);
    await tester.tap(find.text('این شاخه را برای بعد نگه دار'));
    await tester.pumpAndSettle();

    final branch = TreeStore.progress.queue.singleWhere(
      (candidate) => candidate.kind == 'ancestry' && candidate.slotField == 'm',
    );
    expect(branch.done, isFalse);
    expect(branch.deferred, isTrue);
    expect(branch.step, 'name');
    expect(find.text('برای ادامه نگه داشته شد'), findsOneWidget);

    final branchLabel = find.descendant(
      of: find.byType(InteractiveViewer),
      matching: find.text('مادر'),
    );
    expect(branchLabel, findsOneWidget);
    await tester.drag(
      find.byType(InteractiveViewer),
      const Offset(0, 140),
    );
    await tester.pumpAndSettle();
    await tester.tap(branchLabel);
    await tester.pumpAndSettle();
    expect(find.byType(TreeInterviewScreen), findsOneWidget);
    expect(branch.deferred, isFalse);
    expect(branch.done, isFalse);
    expect(branch.step, 'name');

    await tester.tap(find.byTooltip('بازگشت به منو'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeChartScreen), findsOneWidget);
  });

  testWidgets('interview back returns to More and saves the active input',
      (tester) async {
    await _prepare(tester, _family(motherKnown: false));
    final showMore = ValueNotifier<bool>(false);
    addTearDown(showMore.dispose);

    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: ValueListenableBuilder<bool>(
        valueListenable: showMore,
        builder: (context, isMore, _) => isMore
            ? const Center(child: Text('منوی بیشتر'))
            : TreeChartScreen(onReturnToMenu: () => showMore.value = true),
      ),
    ));
    await tester.pumpAndSettle();
    await _openMaternalSlot(tester);
    await tester.tap(find.text('ثبت یا ادامه از طریق مصاحبه'));
    await tester.pumpAndSettle();

    expect(find.byType(TreeInterviewScreen), findsOneWidget);
    final branch = TreeStore.progress.queue.singleWhere(
      (candidate) => candidate.kind == 'ancestry' && candidate.slotField == 'm',
    );
    await tester.enterText(find.byType(TextFormField).first, 'نام در حال تایپ');
    await tester.tap(find.byTooltip('بازگشت به منو'));
    await tester.pumpAndSettle();

    expect(find.text('منوی بیشتر'), findsOneWidget);
    expect(branch.done, isFalse);
    expect(branch.aux['draftInput_name'], 'نام در حال تایپ');
  });
}
