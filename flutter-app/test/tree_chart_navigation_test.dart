import 'dart:math' as math;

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

Finder _interviewMenuArrow() => find.descendant(
      of: find.byType(TreeInterviewScreen),
      matching: find.byTooltip('بازگشت به منو'),
    );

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

  testWidgets(
      'known parents use their person cards instead of duplicate parent tiles',
      (tester) async {
    await _prepare(tester, _family());
    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: const TreeChartScreen(),
    ));
    await tester.pumpAndSettle();

    final chart = find.byType(InteractiveViewer);
    final root = find.descendant(of: chart, matching: find.text('Me Root'));
    final father = find.descendant(of: chart, matching: find.text('Dad'));
    final mother = find.descendant(of: chart, matching: find.text('Mom'));
    expect(root, findsOneWidget);
    expect(father, findsOneWidget);
    expect(mother, findsOneWidget);

    // Dad and Mom themselves have no recorded parents, so their four empty
    // parent fields are valid add tiles. Reza's known parents must not create
    // another pair in their row.
    final fatherTiles = find.descendant(
      of: chart,
      matching: find.text('جایگاه پدر'),
    );
    final motherTiles = find.descendant(
      of: chart,
      matching: find.text('جایگاه مادر'),
    );
    expect(fatherTiles, findsNWidgets(2));
    expect(motherTiles, findsNWidgets(2));
    final nearestKnownParentY =
        math.min(tester.getCenter(father).dy, tester.getCenter(mother).dy);
    for (final tile in <Finder>[fatherTiles, motherTiles]) {
      final tileCenters = tile.evaluate().map((element) {
        final box = element.findRenderObject()! as RenderBox;
        return box.localToGlobal(box.size.center(Offset.zero)).dy;
      });
      expect(
        tileCenters.every((centerY) => centerY < nearestKnownParentY),
        isTrue,
        reason: 'فقط جایگاه نسل بالاترِ والدین باید کادر افزودن داشته باشد',
      );
    }
  });

  testWidgets('only the missing parent receives a root-level add tile',
      (tester) async {
    await _prepare(tester, <String, Person>{
      'me': _person(id: 'me', name: 'Reza', fatherId: 'dad'),
      'dad': _person(id: 'dad', name: 'Dad'),
    });
    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: const TreeChartScreen(),
    ));
    await tester.pumpAndSettle();

    final chart = find.byType(InteractiveViewer);
    final father = find.descendant(of: chart, matching: find.text('Dad'));
    final fatherTiles = find.descendant(
      of: chart,
      matching: find.text('جایگاه پدر'),
    );
    final motherTiles = find.descendant(
      of: chart,
      matching: find.text('جایگاه مادر'),
    );
    expect(father, findsOneWidget);
    expect(fatherTiles, findsOneWidget,
        reason: 'پدرِ رضا ثبت شده است؛ فقط پدرِ پدر در این نمودار خالی است');
    expect(motherTiles, findsNWidgets(2),
        reason: 'مادرِ رضا و مادرِ پدرِ رضا هر دو واقعاً ثبت نشده‌اند');

    final fatherRowY = tester.getCenter(father).dy;
    final maternalTileRows = motherTiles.evaluate().map((element) {
      final box = element.findRenderObject()! as RenderBox;
      return box.localToGlobal(box.size.center(Offset.zero)).dy;
    });
    expect(
      maternalTileRows.where((rowY) => (rowY - fatherRowY).abs() < 1),
      hasLength(1),
      reason: 'کادر مادرِ رضا باید در ردیف والدین کنار کادر پدر قرار بگیرد',
    );
  });

  testWidgets('both missing parents get one add tile each', (tester) async {
    await _prepare(tester, <String, Person>{
      'me': _person(id: 'me', name: 'Reza'),
    });
    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: const TreeChartScreen(),
    ));
    await tester.pumpAndSettle();

    final chart = find.byType(InteractiveViewer);
    expect(
      find.descendant(of: chart, matching: find.text('جایگاه پدر')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chart, matching: find.text('جایگاه مادر')),
      findsOneWidget,
    );
    expect(find.descendant(of: chart, matching: find.text('Reza')),
        findsOneWidget);
  });

  testWidgets(
      'missing-parent tiles coexist with sibling, child, and spouse add tiles',
      (tester) async {
    await _prepare(tester, <String, Person>{
      'me': _person(id: 'me', name: 'Reza'),
      'child': _person(id: 'child', name: 'Child', fatherId: 'me'),
    });
    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: const TreeChartScreen(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('جایگاه پدر'), findsOneWidget);
    expect(find.text('جایگاه مادر'), findsOneWidget);
    expect(find.text('افزودن خواهر یا برادر'), findsOneWidget);
    expect(find.text('افزودن فرزند'), findsOneWidget);
    expect(find.text('افزودن همسر'), findsOneWidget);
    expect(find.text('Child'), findsOneWidget);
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
    expect(find.textContaining('پیش‌نویس حفظ است'), findsOneWidget);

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

    await tester.tap(_interviewMenuArrow());
    await tester.pumpAndSettle();
    expect(find.byType(TreeChartScreen), findsOneWidget);
  });

  testWidgets('interview header arrow returns to home and saves active input',
      (tester) async {
    await _prepare(tester, _family(motherKnown: false));
    final showHome = ValueNotifier<bool>(false);
    final showMore = ValueNotifier<bool>(false);
    var homeReturnCalls = 0;
    addTearDown(showHome.dispose);
    addTearDown(showMore.dispose);

    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: ValueListenableBuilder<bool>(
        valueListenable: showHome,
        builder: (context, isHome, _) => isHome
            ? const Center(child: Text('خانه'))
            : ValueListenableBuilder<bool>(
                valueListenable: showMore,
                builder: (context, isMore, _) => isMore
                    ? const Center(child: Text('منوی بیشتر'))
                    : TreeChartScreen(
                        onReturnToMenu: () => showMore.value = true,
                        onReturnToHome: () {
                          homeReturnCalls++;
                          showHome.value = true;
                        },
                      ),
              ),
      ),
    ));
    await tester.pumpAndSettle();
    await _openMaternalSlot(tester);
    await tester.tap(find.text('ثبت یا ادامه از طریق مصاحبه'));
    await tester.pumpAndSettle();

    expect(find.byType(TreeInterviewScreen), findsOneWidget);
    expect(
      tester
          .widget<TreeInterviewScreen>(find.byType(TreeInterviewScreen))
          .onReturnToHome,
      isNotNull,
    );
    final branch = TreeStore.progress.queue.singleWhere(
      (candidate) => candidate.kind == 'ancestry' && candidate.slotField == 'm',
    );
    await tester.enterText(find.byType(TextFormField).first, 'نام در حال تایپ');
    await tester.tap(_interviewMenuArrow());
    await tester.pumpAndSettle();

    expect(homeReturnCalls, 1);
    expect(showHome.value, isTrue);
    expect(find.text('خانه'), findsOneWidget);
    expect(find.text('منوی بیشتر'), findsNothing,
        reason: 'پیکان بالای فرم باید خانه را باز کند، نه تب بیشتر را');
    expect(branch.done, isFalse);
    expect(branch.aux['draftInput_name'], 'نام در حال تایپ');
  });
}
