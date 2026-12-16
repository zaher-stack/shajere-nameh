import 'dart:math' as math;

import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/session.dart';
import 'package:bagzadeh_baneh/theme.dart';
import 'package:bagzadeh_baneh/tree_chart_screen.dart';
import 'package:bagzadeh_baneh/tree_screen.dart';
import 'package:bagzadeh_baneh/tree_store.dart';
import 'package:bagzadeh_baneh/view_scope.dart';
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
  await tester.tap(find.text('مادرِ Me Root').first);
  await tester.pumpAndSettle();
}

Finder _interviewMenuArrow() => find.descendant(
      of: find.byType(TreeInterviewScreen),
      matching: find.byTooltip('بازگشت به نمودار'),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('chart header back returns to its previous tree page',
      (tester) async {
    await _prepare(tester, _family());
    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const TreeChartScreen(),
              )),
              child: const Text('بازکردن نمودار'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('بازکردن نمودار'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeChartScreen), findsOneWidget);

    await tester.tap(find.byTooltip('بازگشت به شجره‌نامه'));
    await tester.pumpAndSettle();

    expect(find.text('بازکردن نمودار'), findsOneWidget);
    expect(find.byType(TreeChartScreen), findsNothing);
  });

  testWidgets('chart back pops a HomeShell view to its caller', (tester) async {
    await _prepare(tester, _family());
    final activeView = ValueNotifier<Widget?>(null);
    addTearDown(activeView.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: ValueListenableBuilder<Widget?>(
        valueListenable: activeView,
        builder: (context, current, _) => ViewScope(
          depth: current == null ? 0 : 1,
          push: (view) => activeView.value = view,
          pop: () => activeView.value = null,
          child: current ??
              Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () =>
                          openView(context, const TreeChartScreen()),
                      child: const Text('صفحهٔ بیشتر'),
                    ),
                  ),
                ),
              ),
        ),
      ),
    ));
    await tester.tap(find.text('صفحهٔ بیشتر'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeChartScreen), findsOneWidget);

    await tester.tap(find.byTooltip('بازگشت به شجره‌نامه'));
    await tester.pumpAndSettle();
    expect(find.text('صفحهٔ بیشتر'), findsOneWidget);
    expect(find.byType(TreeChartScreen), findsNothing);
  });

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
      'editing a person card keeps a corrected name local and returns to chart',
      (tester) async {
    await _prepare(tester, _family());
    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: const TreeChartScreen(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Me Root').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('بررسی یا اصلاح مشخصات'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeInterviewScreen), findsOneWidget);

    final reject = find.text('رد — نام درست را می‌نویسم');
    await tester.ensureVisible(reject);
    await tester.tap(reject);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Changed Root');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    expect(AppData.instance.byId('me')!.name, 'Me Root');
    expect(TreeStore.progress.queue.single.name, 'Changed Root');
    await tester.tap(find.byTooltip('بازگشت به نمودار'));
    await tester.pumpAndSettle();

    expect(find.byType(TreeChartScreen), findsOneWidget);
    final chart = find.byType(InteractiveViewer);
    expect(
      find.descendant(of: chart, matching: find.text('Changed Root')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: chart,
        matching: find.text('نام پیشنهادی · در انتظار بررسی'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a corrected chart-person name is visible as a pending proposal',
      (tester) async {
    await _prepare(tester, _family());
    final correction = TreeStore.newNode(
      kind: 'chartperson',
      section: 'family',
      personId: 'me',
      prefill: 'Me Root',
      depth: 0,
      step: 'father',
    )..name = 'Changed Root';
    TreeStore.progress.queue = <TNode>[correction];
    await tester.runAsync(TreeStore.save);

    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: const TreeChartScreen(),
    ));
    await tester.pumpAndSettle();

    final chart = find.byType(InteractiveViewer);
    expect(
      find.descendant(of: chart, matching: find.text('Changed Root')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: chart,
        matching: find.text('نام پیشنهادی · در انتظار بررسی'),
      ),
      findsOneWidget,
    );
    expect(AppData.instance.byId('me')!.name, 'Me Root',
        reason: 'نمایش نام پیشنهادی نباید دادهٔ ثبت‌شده را عوض کند');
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
      matching: find.textContaining('پدرِ'),
    );
    final motherTiles = find.descendant(
      of: chart,
      matching: find.textContaining('مادرِ'),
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
      matching: find.textContaining('پدرِ'),
    );
    final motherTiles = find.descendant(
      of: chart,
      matching: find.textContaining('مادرِ'),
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
      find.descendant(of: chart, matching: find.text('پدرِ Reza')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chart, matching: find.text('مادرِ Reza')),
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

    expect(find.text('پدرِ Reza'), findsOneWidget);
    expect(find.text('مادرِ Reza'), findsOneWidget);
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

  testWidgets('interview back returns to chart and saves active input',
      (tester) async {
    await _prepare(tester, _family(motherKnown: false));
    final showHome = ValueNotifier<bool>(false);
    final showMore = ValueNotifier<bool>(false);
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
                    : const TreeChartScreen(),
              ),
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
    await tester.tap(_interviewMenuArrow());
    await tester.pumpAndSettle();

    expect(find.byType(TreeChartScreen), findsOneWidget,
        reason: 'مصاحبه‌ای که از چارت باز شده باید به همان چارت برگردد');
    expect(find.byType(TreeInterviewScreen), findsNothing);
    expect(find.text('خانه'), findsNothing);
    expect(find.text('منوی بیشتر'), findsNothing);
    expect(branch.done, isFalse);
    expect(branch.aux['draftInput_name'], 'نام در حال تایپ');
  });
}
