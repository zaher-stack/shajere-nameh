import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/session.dart';
import 'package:bagzadeh_baneh/theme.dart';
import 'package:bagzadeh_baneh/tree_chart_screen.dart';
import 'package:bagzadeh_baneh/tree_screen.dart';
import 'package:bagzadeh_baneh/tree_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Person _person({
  required String id,
  required String name,
  String given = '',
  String nickname = '',
  String fatherId = '',
  String motherId = '',
  String partnerId = '',
  String gender = 'Male',
}) =>
    Person(
      id: id,
      name: name,
      given: given.isEmpty ? name : given,
      surnameNow: '',
      surnameAtBirth: '',
      nickname: nickname,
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

Map<String, Person> _fixture() => <String, Person>{
      'me': _person(
        id: 'me',
        name: 'Me Root',
        fatherId: 'ancestor-1',
        partnerId: 'side-1',
      ),
      'ancestor-1': _person(
        id: 'ancestor-1',
        name: 'Ancestor One',
        fatherId: 'ancestor-2',
      ),
      'ancestor-2': _person(
        id: 'ancestor-2',
        name: 'Ancestor Two',
        fatherId: 'ancestor-3',
      ),
      'ancestor-3': _person(
        id: 'ancestor-3',
        name: 'Ancestor Three',
        fatherId: 'ancestor-4',
      ),
      'ancestor-4': _person(
        id: 'ancestor-4',
        name: 'Ancestor Four',
        fatherId: 'ancestor-5',
      ),
      'ancestor-5': _person(
        id: 'ancestor-5',
        name: 'Ancestor Five',
        given: 'PrivateGivenFive',
        nickname: 'PrivateNickFive',
        fatherId: 'ancestor-6',
      ),
      'ancestor-6': _person(id: 'ancestor-6', name: 'Ancestor Six'),
      'side-1': _person(
        id: 'side-1',
        name: 'Side One',
        partnerId: 'me',
        fatherId: 'side-2',
      ),
      'side-2': _person(
        id: 'side-2',
        name: 'Side Two',
        partnerId: 'side-3',
      ),
      'side-3': _person(
        id: 'side-3',
        name: 'Side Three',
        fatherId: 'side-4',
      ),
      'side-4': _person(
        id: 'side-4',
        name: 'Side Four',
        partnerId: 'side-5',
      ),
      'side-5': _person(id: 'side-5', name: 'Hidden Lateral Five'),
    };

Future<void> _prepareTestData() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  Session.reset();
  Session.myId = 'me';
  TreeStore.reportSender = (channel, payload) async => false;
  final data = AppData.instance;
  data.ensureLoaded();
  data.clans = <SubClan>[];
  data.events = <Map<String, dynamic>>[];
  await data.replacePersons(_fixture());
  await TreeStore.reset();
  await TreeStore.load();
}

Future<void> _openChart(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(
    theme: Brand.theme(),
    home: const TreeChartScreen(),
  ));
  await tester.pumpAndSettle();
}

Future<void> _openMaternalSlot(WidgetTester tester) async {
  // The blank maternal slot sits above the centered root card; pan it into the
  // viewport before tapping, as a user would on a phone.
  await tester.drag(find.byType(InteractiveViewer), const Offset(0, 120));
  await tester.pumpAndSettle();
  await tester.tap(find.text('جایگاه مادر').first);
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(_prepareTestData);

  testWidgets('chart navigation, zoom, search, and name-only ancestor privacy',
      (tester) async {
    await _openChart(tester);

    expect(find.text('چارت شجره‌نامه'), findsOneWidget);
    expect(find.text('Me Root'), findsOneWidget);
    expect(find.text('شجره پدری'), findsOneWidget);
    expect(find.text('شجره مادری'), findsOneWidget);
    expect(find.byTooltip('بزرگ‌نمایی'), findsOneWidget);
    expect(find.byTooltip('کوچک‌نمایی'), findsOneWidget);
    expect(find.byTooltip('مرکز کردن نمودار'), findsOneWidget);

    final search = find.byType(TextField).first;
    await tester.enterText(search, 'PrivateGivenFive');
    await tester.pumpAndSettle();
    expect(find.text('فردی در محدودهٔ قابل‌نمایش پیدا نشد'), findsOneWidget,
        reason: 'جزئیات اجداد دور نباید از راه جست‌وجو افشا شود');
    expect(find.text('Ancestor Five'), findsNothing,
        reason: 'جست‌وجوی یک نام خصوصی نباید نتیجهٔ نیای دور را لو بدهد');

    await tester.enterText(search, 'Hidden Lateral Five');
    await tester.pumpAndSettle();
    expect(find.text('فردی در محدودهٔ قابل‌نمایش پیدا نشد'), findsOneWidget,
        reason: 'شاخهٔ جانبی بیرون از درجهٔ چهار نباید پیدا شود');

    await tester.enterText(search, 'Ancestor Five');
    await tester.pumpAndSettle();
    final ancestorResult = find.descendant(
      of: find.byType(ListTile).first,
      matching: find.text('Ancestor Five'),
    );
    expect(ancestorResult, findsOneWidget,
        reason: 'نام نیای مستقیم دور باید قابل جست‌وجو باشد');
    await tester.tap(ancestorResult);
    await tester.pumpAndSettle();
    expect(find.text('نیای مستقیم · فقط نام'), findsWidgets);
    await tester.tap(find.byTooltip('مرکز کردن نمودار'));
    await tester.pumpAndSettle();

    final ancestorLabel = find.descendant(
      of: find.byType(InteractiveViewer),
      matching: find.text('Ancestor Five'),
    );
    expect(ancestorLabel, findsOneWidget);
    final ancestorCard = find.ancestor(
      of: ancestorLabel,
      matching: find.byType(InkWell),
    );
    expect(ancestorCard, findsOneWidget);
    await tester.tap(ancestorCard);
    await tester.pumpAndSettle();
    expect(find.text('نیای مستقیم · نمایش نامی'), findsOneWidget);
    expect(find.text('PrivateGivenFive'), findsNothing);
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    expect(find.text('چارت شجره‌نامه'), findsOneWidget);

    await tester.tap(find.text('شجره پدری'));
    await tester.pumpAndSettle();
    expect(find.textContaining('شجره پدری · پیش‌نویس'), findsOneWidget);

    await tester.tap(find.byTooltip('بزرگ‌نمایی'));
    await tester.pump();
    await tester.tap(find.byTooltip('کوچک‌نمایی'));
    await tester.pump();
    await tester.tap(find.byTooltip('مرکز کردن نمودار'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.textContaining('نسل‌ها'));
    await tester.pumpAndSettle();
    final parentSlider = find.byType(Slider).first;
    final sliderRect = tester.getRect(parentSlider);
    await tester.tapAt(Offset(sliderRect.right - 8, sliderRect.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('8 نسل'), findsOneWidget);
    await tester.tap(find.text('اعمال'));
    await tester.pumpAndSettle();
    expect(find.textContaining('8 / 2 / 1'), findsOneWidget);

    await tester.tap(find.byTooltip('خروجی تصویر یا PDF'));
    await tester.pumpAndSettle();
    expect(find.text('خروجی چارت انتخاب‌شده'), findsOneWidget);
    expect(find.text('اشتراک تصویر PNG'), findsOneWidget);
    expect(find.text('ذخیره تصویر PNG'), findsOneWidget);
    expect(find.text('اشتراک PDF (قابل چاپ)'), findsOneWidget);
    expect(find.text('ذخیره PDF'), findsOneWidget);
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'name confirmation identifies the registered person and states the relationship',
      (tester) async {
    final people = _fixture();
    people['me'] = _person(
      id: 'me',
      name: 'رضا',
      fatherId: 'ancestor-1',
      motherId: 'khatoon',
    );
    people['khatoon'] = _person(
      id: 'khatoon',
      name: 'خاتون آزادی',
      gender: 'Female',
      fatherId: 'hassan',
    );
    people['hassan'] = _person(id: 'hassan', name: 'حسن');
    await AppData.instance.replacePersons(people);

    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'maternal',
      slotAnchor: 'me',
      slotField: 'm',
      prefill: 'خاتون آزادی',
      depth: 1,
    );
    TreeStore.progress.queue = <TNode>[task];
    await TreeStore.save();

    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: TreeInterviewScreen(
        section: 'maternal',
        startNodeId: task.id,
        returnToChart: true,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('خاتون آزادی، فرزند حسن'), findsOneWidget);
    expect(find.textContaining('نسبت با رضا: مادر'), findsOneWidget);
    expect(find.textContaining('این پرسش دربارهٔ مادرِ رضا'), findsOneWidget);
    expect(find.textContaining('آیا همین شخص منظور شماست؟'), findsOneWidget);
  });

  testWidgets(
      'confirmed ancestor is followed immediately into that person’s parent line',
      (tester) async {
    await AppData.instance.replacePersons(<String, Person>{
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
      'fatemeh': _person(id: 'fatemeh', name: 'فاطمه', gender: 'Female'),
    });
    final task = TreeStore.newNode(
      kind: 'ancestry',
      section: 'paternal',
      slotAnchor: 'me',
      slotField: 'f',
      prefill: 'احمدی',
      depth: 1,
    );
    TreeStore.progress.queue = <TNode>[task];
    await TreeStore.save();

    await tester.pumpWidget(MaterialApp(
      theme: Brand.theme(),
      home: TreeInterviewScreen(
        section: 'paternal',
        startNodeId: task.id,
        returnToChart: true,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأیید').first);
    await tester.pumpAndSettle();
    expect(find.text('نام پدر احمدی'), findsOneWidget);

    await tester.tap(find.text('تأیید').first);
    await tester.pumpAndSettle();
    expect(find.text('نام پدر محمد'), findsOneWidget,
        reason: 'بعد از تأیید محمد باید والدین خود محمد پرسیده شود');

    final mohammadBranch = TreeStore.progress.queue
        .where(
            (candidate) => candidate.personId == 'mohammad' && !candidate.done)
        .first;
    expect(mohammadBranch.step, 'father');
    expect(mohammadBranch.deferred, isFalse);
  });

  testWidgets('chart shows siblings and relationship-edit actions',
      (tester) async {
    final people = _fixture();
    people['me'] = _person(
      id: 'me',
      name: 'Me Root',
      fatherId: 'dad',
      motherId: 'mom',
      partnerId: 'side-1',
    );
    people['dad'] = _person(id: 'dad', name: 'Dad');
    people['mom'] = _person(id: 'mom', name: 'Mom', gender: 'Female');
    people['sibling'] = _person(
      id: 'sibling',
      name: 'Sibling of Me',
      fatherId: 'dad',
      motherId: 'mom',
    );
    await AppData.instance.replacePersons(people);

    await _openChart(tester);
    expect(find.text('Sibling of Me'), findsOneWidget);
    expect(find.text('افزودن خواهر یا برادر'), findsOneWidget);
    final chart = find.byType(InteractiveViewer);
    final rootLabel = find.descendant(
      of: chart,
      matching: find.text('Me Root'),
    );
    final spouseLabel = find.descendant(
      of: chart,
      matching: find.text('Side One'),
    );
    expect(rootLabel, findsOneWidget);
    expect(spouseLabel, findsOneWidget);
    expect(
      (tester.getCenter(rootLabel).dx - tester.getCenter(spouseLabel).dx).abs(),
      lessThan(250),
      reason: 'همسر باید کنار فردِ مبنا باشد، نه پشت گروه خواهر و برادرها',
    );
    await tester.tap(find.text('Me Root').first);
    await tester.pumpAndSettle();
    expect(find.text('افزودن یا ویرایش همسر'), findsOneWidget);
    expect(find.text('افزودن یا ویرایش فرزندان'), findsOneWidget);
    expect(find.text('افزودن یا ویرایش خواهر و برادر'), findsOneWidget);
  });

  testWidgets('chart opens the same draft in interview and returns to chart',
      (tester) async {
    await _openChart(tester);
    await _openMaternalSlot(tester);
    await tester.tap(find.text('ثبت یا ادامه از طریق مصاحبه'));
    await tester.pumpAndSettle();

    expect(find.byType(TreeInterviewScreen), findsOneWidget);
    final pending = TreeStore.progress.queue.singleWhere(
        (node) => node.kind == 'ancestry' && node.slotField == 'm');
    expect(pending.done, isFalse);
    expect(TreeStore.progress.reportQueue, isEmpty,
        reason: 'ایجاد پیش‌نویس نباید به شبکه یا Family Echo چیزی بفرستد');

    await tester.tap(find.byTooltip('بازگشت به نمودار'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeChartScreen), findsOneWidget);
    expect(
      TreeStore.progress.queue
          .any((node) => node.id == pending.id && !node.done),
      isTrue,
      reason: 'برگشت به چارت باید همان پیش‌نویس باز را نگه دارد، نه undo کند',
    );
  });

  testWidgets(
      'mismatch stays in the local draft and leaves tree data unchanged',
      (tester) async {
    await _openChart(tester);
    await tester.tap(find.text('Me Root').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('بررسی یا اصلاح مشخصات'));
    await tester.pumpAndSettle();

    expect(find.byType(TreeInterviewScreen), findsOneWidget);
    await tester.ensureVisible(find.text('رد — نام درست را می‌نویسم'));
    await tester.tap(find.text('رد — نام درست را می‌نویسم'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Changed Root');
    await tester.tap(find.text('بعد'));
    await tester.pumpAndSettle();

    expect(AppData.instance.byId('me')!.name, 'Me Root',
        reason: 'تصحيح باید دادهٔ اصلی را مستقیم تغییر ندهد');
    expect(TreeStore.progress.reportQueue, hasLength(1));
    expect(TreeStore.progress.reportQueue.single['kind'], 'mismatch');
    expect(TreeStore.progress.reportQueue.single['userValue'], 'Changed Root');
    expect(
        TreeStore.progress.queue.any((n) => n.name == 'Changed Root'), isTrue,
        reason: 'مقدار واردشده باید در پیش‌نویس محلی باقی بماند');

    await tester.tap(find.byTooltip('بازگشت به نمودار'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeChartScreen), findsOneWidget);
  });

  testWidgets('a chart branch can be deferred and resumed at the same step',
      (tester) async {
    await _openChart(tester);
    await _openMaternalSlot(tester);
    const deferLabel = 'این شاخه را برای بعد نگه دار';
    expect(find.text(deferLabel), findsOneWidget);
    await tester.tap(find.text(deferLabel));
    await tester.pumpAndSettle();

    expect(TreeStore.progress.reportQueue, isEmpty,
        reason: 'کنارگذاشتن شاخه نباید گزارش ساختگی ارسال کند');
    final deferred = TreeStore.progress.queue.singleWhere(
        (node) => node.kind == 'ancestry' && node.slotField == 'm');
    expect(deferred.done, isFalse);
    expect(deferred.deferred, isTrue);
    expect(deferred.step, 'name');
    expect(find.text('برای ادامه نگه داشته شد'), findsOneWidget);

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, 140));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مادر').first);
    await tester.pumpAndSettle();
    expect(find.byType(TreeInterviewScreen), findsOneWidget);
    expect(deferred.done, isFalse);
    expect(deferred.deferred, isFalse);
    expect(deferred.step, 'name');

    await tester.tap(find.byTooltip('بازگشت به نمودار'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeChartScreen), findsOneWidget);
  });
}
