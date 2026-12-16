import 'dart:convert';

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

  testWidgets('partial input autosaves and survives a cold reload',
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

    await _openTask(tester, task);
    await tester.enterText(find.byType(TextFormField).first, 'نام ناتمام');
    await tester.runAsync(TreeStore.save);

    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    final raw = prefs!.getString('tree_prog_me');
    expect(raw, isNotNull);
    final onDisk = TreeProgress()
      ..fromJson(jsonDecode(raw!) as Map<String, dynamic>);
    expect(onDisk.queue.single.step, 'name');
    expect(onDisk.queue.single.aux['draftInput_name'], 'نام ناتمام');

    final restored = await tester.runAsync(() async {
      await TreeStore.clearMemoryCacheForTesting();
      return TreeStore.load();
    });
    expect(restored!.queue.single.step, 'name');
    expect(restored.queue.single.aux['draftInput_name'], 'نام ناتمام');
  });

  testWidgets('a found spouse shows parents and clan before selection',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(
        id: 'me',
        name: 'رضا',
        fatherId: 'father',
        motherId: 'mother',
      ),
      'father': _person(id: 'father', name: 'پدر رضا'),
      'mother': _person(id: 'mother', name: 'مادر رضا', gender: 'Female'),
      'sibling': _person(
        id: 'sibling',
        name: 'خواهر رضا',
        fatherId: 'father',
        motherId: 'mother',
        partnerId: 'partner',
        gender: 'Female',
      ),
      'partner': _person(
        id: 'partner',
        name: 'همسر ثبت‌شده',
        fatherId: 'partner-father',
        motherId: 'partner-mother',
      ),
      'partner-father': _person(id: 'partner-father', name: 'پدر همسر'),
      'partner-mother': _person(
        id: 'partner-mother',
        name: 'مادر همسر',
        gender: 'Female',
      ),
    });
    AppData.instance.clans = <SubClan>[
      SubClan(id: 7, name: 'شاخهٔ شمالی', anchor: '', desc: ''),
    ];
    AppData.instance.byId('partner')!.subClanId = 7;
    final task = TreeStore.newNode(
      kind: 'sibling',
      section: 'family',
      slotAnchor: 'me',
      slotField: 'sib',
      personId: 'sibling',
      depth: 2,
      step: 'spName',
    )
      ..name = 'خواهر رضا'
      ..marital = 1;

    await _openTask(tester, task);
    await tester.enterText(find.byType(TextFormField).first, 'همسر ثبت‌شده');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    expect(find.text('فرد یا نام مشابه در شجره پیدا شد'), findsOneWidget);
    expect(find.text('پدر: پدر همسر'), findsOneWidget);
    expect(find.text('مادر: مادر همسر'), findsOneWidget);
    expect(find.text('شاخهٔ طایفه: شاخهٔ شمالی'), findsOneWidget);

    await tester.tap(find.text('همسر ثبت‌شده، فرزند پدر همسر'));
    await tester.pumpAndSettle();
    expect(task.aux['spPersonId'], 'partner');
    expect(task.aux['spName'], 'همسر ثبت‌شده');
    expect(task.step, 'spAlive');
    expect(TreeStore.progress.reportQueue, isEmpty,
        reason: 'تأیید همان همسر ثبت‌شده نباید به‌عنوان نام جدید گزارش شود');
  });

  testWidgets('rejecting a recorded spouse does not silently select them',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(
        id: 'me',
        name: 'رضا',
        fatherId: 'father',
        motherId: 'mother',
      ),
      'father': _person(id: 'father', name: 'پدر رضا'),
      'mother': _person(id: 'mother', name: 'مادر رضا', gender: 'Female'),
      'sibling': _person(
        id: 'sibling',
        name: 'خواهر رضا',
        fatherId: 'father',
        motherId: 'mother',
        partnerId: 'partner',
        gender: 'Female',
      ),
      'partner': _person(
        id: 'partner',
        name: 'همسر ثبت‌شده',
        fatherId: 'partner-father',
        motherId: 'partner-mother',
      ),
      'partner-father': _person(id: 'partner-father', name: 'پدر همسر'),
      'partner-mother': _person(
        id: 'partner-mother',
        name: 'مادر همسر',
        gender: 'Female',
      ),
    });
    final task = TreeStore.newNode(
      kind: 'sibling',
      section: 'family',
      slotAnchor: 'me',
      slotField: 'sib',
      personId: 'sibling',
      depth: 2,
      step: 'spName',
    )
      ..name = 'خواهر رضا'
      ..marital = 1;

    await _openTask(tester, task);
    await tester.enterText(find.byType(TextFormField).first, 'همسر ثبت‌شده');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();
    expect(find.text('پدر: پدر همسر'), findsOneWidget);
    expect(find.text('مادر: مادر همسر'), findsOneWidget);

    await tester.tap(find.text('هیچ‌کدام؛ نام واردشده فرد دیگری است'));
    await tester.pumpAndSettle();
    expect(task.aux['spPersonId'], isEmpty);
    expect(task.aux['spName'], 'همسر ثبت‌شده');
    expect(task.step, 'spAlive');
    expect(
      TreeStore.progress.reportQueue.any((report) =>
          report['field'] == 'pid' &&
          (report['notes'] as List).any(
              (note) => note.toString().contains('همسر ثبت‌شده را رد کرد'))),
      isTrue,
    );
  });

  testWidgets('an unlisted spouse can be recorded with their parents',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(
        id: 'me',
        name: 'رضا',
        fatherId: 'father',
        motherId: 'mother',
      ),
      'father': _person(id: 'father', name: 'پدر رضا'),
      'mother': _person(id: 'mother', name: 'مادر رضا', gender: 'Female'),
      'sibling': _person(
        id: 'sibling',
        name: 'خواهر رضا',
        fatherId: 'father',
        motherId: 'mother',
        gender: 'Female',
      ),
    });
    final task = TreeStore.newNode(
      kind: 'sibling',
      section: 'family',
      slotAnchor: 'me',
      slotField: 'sib',
      personId: 'sibling',
      depth: 2,
      step: 'spName',
    )
      ..name = 'خواهر رضا'
      ..marital = 1;

    await _openTask(tester, task);
    await tester.enterText(find.byType(TextFormField).first, 'همسر تازه');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();
    expect(task.aux['spPersonId'], isEmpty);
    expect(task.step, 'spAlive');

    await tester.tap(find.text('فوت شده'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'فامیلی تازه');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('خیر'));
    await tester.pumpAndSettle();

    expect(find.text('نام پدر همسر تازه'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'پدر تازه');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();
    expect(
      TreeStore.progress.queue.any((candidate) =>
          candidate.kind == 'ancestry' &&
          candidate.slotAnchor == 'draft-spouse:${task.id}' &&
          candidate.slotField == 'f' &&
          candidate.name == 'پدر تازه'),
      isTrue,
      reason: 'والد نام‌برده باید در پیش‌نویس همسر ثبت و قابل ادامه باشد',
    );
  });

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
    expect(
      find.text('آیا نام مادرِ رضا «خاتون آزادی، فرزند حسن» است؟'),
      findsOneWidget,
    );
    expect(find.text('تأیید'), findsOneWidget);
    expect(find.text('رد — نام درست را می‌نویسم'), findsOneWidget);
  });

  testWidgets(
      'rejecting a recorded ancestor name accepts correction and advances',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(id: 'me', name: 'رضا', fatherId: 'father'),
      'father': _person(
        id: 'father',
        name: 'ظاهر احمدی',
        fatherId: 'grandfather',
      ),
      'grandfather': _person(id: 'grandfather', name: 'محمدبگ'),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'f',
      prefill: 'ظاهر احمدی',
      depth: 1,
      step: 'name',
    );

    await _openTask(tester, task);
    expect(
      find.text('آیا نام پدرِ رضا «ظاهر احمدی، فرزند محمدبگ» است؟'),
      findsOneWidget,
    );
    final reject = find.text('رد — نام درست را می‌نویسم');
    await tester.ensureVisible(reject);
    await tester.tap(reject);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'سوران تازه‌نام');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    expect(task.name, 'سوران تازه‌نام');
    expect(task.personId, isEmpty);
    expect(task.aux['ignoreSlotOccupant'], '1');
    expect(task.step, 'father');
    expect(find.text('نام پدر سوران تازه‌نام'), findsOneWidget);
    expect(
      TreeStore.progress.reportQueue.any((report) =>
          report['kind'] == 'mismatch' &&
          report['userValue'] == 'سوران تازه‌نام'),
      isTrue,
    );
  });

  testWidgets(
      'rejecting a recorded parent requires correction and continues the interview',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(id: 'me', name: 'رضا', fatherId: 'father'),
      'father': _person(
        id: 'father',
        name: 'ظاهر احمدی',
        fatherId: 'grandfather',
      ),
      'grandfather': _person(id: 'grandfather', name: 'محمدبگ'),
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
    expect(
      find.text('آیا نام پدرِ رضا «ظاهر احمدی، فرزند محمدبگ» است؟'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('رد — نام درست را می‌نویسم'));
    await tester.tap(find.text('رد — نام درست را می‌نویسم'));
    await tester.pumpAndSettle();

    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.textContaining('والد ثبت‌شده را رد کردید'), findsOneWidget);
    expect(find.text('نمی‌دانم — برای بعد نگه دار'), findsNothing);
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();
    expect(task.step, 'father', reason: 'رد نباید گام را بی‌نام جلو ببرد');
    expect(find.textContaining('نام درست را وارد کنید'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'سوران تازه‌نام');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    final correctedBranch = TreeStore.progress.queue.firstWhere(
      (candidate) => candidate.id != task.id,
    );
    expect(correctedBranch.name, 'سوران تازه‌نام');
    expect(correctedBranch.aux['ignoreSlotOccupant'], '1');
    expect(correctedBranch.step, 'father');
    expect(find.text('نام پدر سوران تازه‌نام'), findsOneWidget);
    expect(task.step, 'mother',
        reason: 'پس از ثبت اصلاح، شاخهٔ مصاحبه به گام بعد رفت');
  });

  testWidgets('a manually typed registered person must be selected explicitly',
      (tester) async {
    await _prepare(tester: tester, people: <String, Person>{
      'me': _person(id: 'me', name: 'رضا', motherId: 'mother'),
      'mother': _person(
        id: 'mother',
        name: 'مادر ثبت‌شده',
        fatherId: 'grandfather',
        motherId: 'grandmother',
        gender: 'Female',
      ),
      'grandfather': _person(id: 'grandfather', name: 'پدر مادر'),
      'grandmother': _person(
        id: 'grandmother',
        name: 'مادر مادر',
        gender: 'Female',
      ),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'maternal',
      slotAnchor: 'me',
      slotField: 'm',
      depth: 1,
      step: 'name',
    );

    await _openTask(tester, task);
    expect(
      find.text('آیا نام مادرِ رضا «مادر ثبت‌شده، فرزند پدر مادر» است؟'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('رد — نام درست را می‌نویسم'));
    await tester.tap(find.text('رد — نام درست را می‌نویسم'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'مادر ثبت‌شده');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    expect(find.text('فرد یا نام مشابه در شجره پیدا شد'), findsOneWidget);
    expect(find.text('پدر: پدر مادر'), findsOneWidget);
    expect(find.text('مادر: مادر مادر'), findsOneWidget);
    await tester.tap(find.text('مادر ثبت‌شده، فرزند پدر مادر'));
    await tester.pumpAndSettle();
    expect(task.personId, 'mother');
    expect(task.step, 'father');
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

  testWidgets('interview header back returns to its previous tree page',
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
                ),
              )),
              child: const Text('صفحهٔ بخش شجره'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('صفحهٔ بخش شجره'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeInterviewScreen), findsOneWidget);

    await tester.enterText(
        find.byType(TextFormField).first, 'نام در حال ویرایش');
    await tester.tap(find.byTooltip('بازگشت به شجره‌نامه'));
    await tester.pumpAndSettle();

    expect(find.text('صفحهٔ بخش شجره'), findsOneWidget);
    expect(find.byType(TreeInterviewScreen), findsNothing);
    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    final raw = prefs!.getString('tree_prog_me')!;
    final restored = TreeProgress()
      ..fromJson(jsonDecode(raw) as Map<String, dynamic>);
    expect(restored.queue.single.step, 'name');
    expect(restored.queue.single.aux['draftInput_name'], 'نام در حال ویرایش');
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
    await tester.ensureVisible(find.text('رد — نام درست را می‌نویسم'));
    await tester.tap(find.text('رد — نام درست را می‌نویسم'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'خاتون آزادی');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    expect(find.text('فرد یا نام مشابه در شجره پیدا شد'), findsOneWidget);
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
    await tester.ensureVisible(find.text('رد — نام درست را می‌نویسم'));
    await tester.tap(find.text('رد — نام درست را می‌نویسم'));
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
    await tester.ensureVisible(find.text('رد — نام درست را می‌نویسم'));
    await tester.tap(find.text('رد — نام درست را می‌نویسم'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'حسن');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    expect(find.text('فرد یا نام مشابه در شجره پیدا شد'), findsOneWidget);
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
