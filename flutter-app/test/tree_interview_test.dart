import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/session.dart';
import 'package:bagzadeh_baneh/theme.dart';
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
      partnerId: '',
      partnerName: '',
      birthYear: '',
      birthPlace: '',
      bio: '',
      mobile: '',
      address: '',
      profession: '',
    );

Future<void> _prepare({
  required WidgetTester tester,
  required Map<String, Person> people,
}) async {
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

Future<void> _openTask(WidgetTester tester, TNode task) async {
  TreeStore.progress.queue = <TNode>[task];
  await tester.runAsync(TreeStore.save);
  await tester.pumpWidget(MaterialApp(
    theme: Brand.theme(),
    home: TreeInterviewScreen(
      section: task.section,
      startNodeId: task.id,
      returnToChart: true,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('known-name confirmation shows father and relationship context',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(
        id: 'me',
        name: 'رضا',
        fatherId: 'father',
        motherId: 'khatoon',
      ),
      'father': _person(id: 'father', name: 'پدر رضا'),
      'khatoon': _person(
        id: 'khatoon',
        name: 'خاتون آزادی',
        gender: 'Female',
        fatherId: 'hassan',
      ),
      'hassan': _person(id: 'hassan', name: 'حسن'),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'maternal',
      slotAnchor: 'me',
      slotField: 'm',
      prefill: 'خاتون آزادی',
      depth: 1,
    );

    await _openTask(tester, task);

    expect(find.text('خاتون آزادی، فرزند حسن'), findsOneWidget);
    expect(find.textContaining('نسبت با رضا: مادر'), findsOneWidget);
    expect(find.textContaining('این پرسش دربارهٔ مادرِ رضا'), findsOneWidget);
    expect(find.textContaining('آیا همین شخص منظور شماست؟'), findsOneWidget);
  });

  testWidgets(
      'confirming an ancestor follows that person’s parent line immediately',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(id: 'me', name: 'رضا', fatherId: 'ahmad'),
      'ahmad': _person(
        id: 'ahmad',
        name: 'احمدی',
        fatherId: 'mohammad',
        motherId: 'fatemeh',
      ),
      'mohammad': _person(
        id: 'mohammad',
        name: 'محمد',
        fatherId: 'ali',
        motherId: 'sara',
      ),
      'ali': _person(id: 'ali', name: 'علی'),
      'sara': _person(id: 'sara', name: 'سارا', gender: 'Female'),
      'fatemeh': _person(
        id: 'fatemeh',
        name: 'فاطمه',
        gender: 'Female',
      ),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'f',
      prefill: 'احمدی',
      depth: 1,
    );

    await _openTask(tester, task);
    await tester.tap(find.text('تأیید').first);
    await tester.pumpAndSettle();
    expect(find.text('نام پدر احمدی'), findsOneWidget);

    await tester.tap(find.text('تأیید').first);
    await tester.pumpAndSettle();
    expect(find.text('نام پدر محمد'), findsOneWidget,
        reason: 'محمد شناسایی شد؛ باید بلافاصله والدین او پرسیده شوند');

    expect(
      TreeStore.progress.queue.where((candidate) => !candidate.done),
      isNotEmpty,
      reason: 'شاخهٔ مصاحبه پس از دنبال‌کردن اجداد باز می‌ماند',
    );
  });

  testWidgets('form back only undoes one step and never pops the interview',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(id: 'me', name: 'رضا'),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'f',
      depth: 1,
      step: 'name',
    );
    TreeStore.progress.queue = <TNode>[task];
    await tester.runAsync(TreeStore.save);

    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => TreeInterviewScreen(
                  section: 'paternal',
                  startNodeId: task.id,
                  returnToChart: true,
                ),
              )),
              child: const Text('بازکردن مصاحبه'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('بازکردن مصاحبه'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeInterviewScreen), findsOneWidget);

    // With no earlier answer, the in-form back control is a no-op rather than
    // popping the route back to the chart/launcher.
    await tester.tap(find.text('برگشت').last);
    await tester.pumpAndSettle();
    expect(find.byType(TreeInterviewScreen), findsOneWidget);
    expect(find.text('بازکردن مصاحبه'), findsNothing);

    await tester.enterText(find.byType(TextFormField).first, 'پدر تازه');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();
    expect(find.textContaining('نام پدر پدر تازه'), findsOneWidget);
    expect(task.step, 'father');

    // One press restores the immediately previous workflow step only.
    await tester.tap(find.text('برگشت').last);
    await tester.pumpAndSettle();
    expect(find.byType(TreeInterviewScreen), findsOneWidget);
    expect(find.textContaining('نام پدر پدر تازه'), findsNothing);
    expect(find.text('نام پدر رضا'), findsOneWidget);
    expect(TreeStore.progress.queue.single.step, 'name');
  });

  testWidgets('skipping a branch preserves its step and typed draft for resume',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(id: 'me', name: 'رضا'),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'f',
      depth: 1,
      step: 'name',
    );
    TreeStore.progress.queue = <TNode>[task];
    await tester.runAsync(TreeStore.save);

    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: TreeInterviewScreen(
        section: 'paternal',
        startNodeId: task.id,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'پدر تازه');
    await tester.tap(find.text('نمی‌دانم — برای بعد نگه دار'));
    await tester.pumpAndSettle();

    expect(task.done, isFalse);
    expect(task.deferred, isTrue);
    expect(task.step, 'name');
    expect(task.aux['draftInput_name'], 'پدر تازه');
    expect(find.text('شاخهٔ فعال دیگری در این بخش باقی نمانده است.'),
        findsOneWidget);

    await tester.tap(find.text('ادامهٔ پدر'));
    await tester.pumpAndSettle();
    expect(task.deferred, isFalse);
    expect(task.done, isFalse);
    expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .initialValue,
        'پدر تازه');
  });

  testWidgets('reselecting a rejected known name is reported for review',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(id: 'me', name: 'رضا', motherId: 'khatoon'),
      'khatoon': _person(
        id: 'khatoon',
        name: 'خاتون آزادی',
        gender: 'Female',
        fatherId: 'hassan',
      ),
      'hassan': _person(id: 'hassan', name: 'حسن'),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'maternal',
      slotAnchor: 'me',
      slotField: 'm',
      prefill: 'خاتون آزادی',
      depth: 1,
    );

    await _openTask(tester, task);
    await tester.tap(find.text('رد — اصلاح می‌کنم'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'خاتون آزادی');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    expect(find.text('نام مشابه در شجره پیدا شد'), findsOneWidget);
    final candidate = find.text('خاتون آزادی، فرزند حسن');
    expect(candidate, findsOneWidget);
    await tester.tap(candidate);
    await tester.pumpAndSettle();

    expect(TreeStore.progress.reportQueue, hasLength(1));
    final report = TreeStore.progress.reportQueue.single;
    expect(report['kind'], 'mismatch');
    expect(report['pid'], 'khatoon');
    expect(report['userValue'], 'خاتون آزادی');
  });

  testWidgets('rejecting the same candidate is reported as a mismatch',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(id: 'me', name: 'رضا', motherId: 'khatoon'),
      'khatoon': _person(
        id: 'khatoon',
        name: 'خاتون آزادی',
        gender: 'Female',
        fatherId: 'hassan',
      ),
      'hassan': _person(id: 'hassan', name: 'حسن'),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'maternal',
      slotAnchor: 'me',
      slotField: 'm',
      prefill: 'خاتون آزادی',
      depth: 1,
    );

    await _openTask(tester, task);
    await tester.tap(find.text('رد — اصلاح می‌کنم'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'خاتون آزادی');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('هیچ‌کدام؛ نام واردشده فرد دیگری است'));
    await tester.pumpAndSettle();

    expect(TreeStore.progress.reportQueue, hasLength(1));
    final report = TreeStore.progress.reportQueue.single;
    expect(report['kind'], 'mismatch');
    expect(report['pid'], 'khatoon');
    expect(report['userValue'], 'خاتون آزادی');
    expect(report['notes'],
        contains('کاربر پس از دیدن مشخصات هویتی، این فرد ثبت‌شده را رد کرد.'));
  });

  testWidgets('reselecting a rejected parent is reported for review',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(id: 'me', name: 'رضا', fatherId: 'father'),
      'father': _person(
        id: 'father',
        name: 'حسن',
        fatherId: 'grandfather',
      ),
      'grandfather': _person(id: 'grandfather', name: 'رحیم'),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'self',
      personId: 'me',
      prefill: 'رضا',
      depth: 0,
      step: 'father',
    );

    await _openTask(tester, task);
    await tester.tap(find.text('رد — اصلاح'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'حسن');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    expect(find.text('نام مشابه در شجره پیدا شد'), findsOneWidget);
    final candidate = find.text('حسن، فرزند رحیم');
    expect(candidate, findsOneWidget);
    await tester.tap(candidate);
    await tester.pumpAndSettle();

    expect(TreeStore.progress.reportQueue, hasLength(1));
    final report = TreeStore.progress.reportQueue.single;
    expect(report['kind'], 'mismatch');
    expect(report['field'], 'f');
    expect(report['pid'], 'father');
    expect(report['userValue'], 'حسن');
  });
}
