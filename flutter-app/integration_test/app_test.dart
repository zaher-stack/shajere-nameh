import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bagzadeh_baneh/main.dart' as app;

Future<void> wait(WidgetTester t, int sec) async {
  // Keep rendering while waiting so the app's frame watchdog does not mistake
  // an idle integration-test delay for a device that has stopped drawing.
  var remaining = sec;
  while (remaining > 0) {
    final interval = remaining > 2 ? 2 : remaining;
    await Future.delayed(Duration(seconds: interval));
    await t.pump();
    remaining -= interval;
  }
}

/// انتظار هوشمند: هر ۳ ثانیه بررسی می‌کند تا شرط برقرار شود
Future<bool> waitFor(WidgetTester t, bool Function() cond,
    {int maxSec = 60}) async {
  for (var i = 0; i < maxSec ~/ 3; i++) {
    await wait(t, 3);
    if (cond()) return true;
  }
  return cond();
}

Future<void> tryLogin(WidgetTester t) async {
  if (find.byType(TextField).evaluate().isEmpty) return; // خانه یا درگاه بدون فیلد
  await loginWith(t, 'I9I3B-ADMIN-BQM3-W96QG9');
}

// ===== role tests helpers =====
Future<void> launchApp(WidgetTester t,
    {Future<void> Function()? beforeLaunch}) async {
  // Detach any prior route/tab tree before changing persisted auth state or
  // calling runApp again; a stale TextField must not be mistaken for the gate.
  await t.pumpWidget(const SizedBox.shrink());
  if (beforeLaunch != null) {
    await beforeLaunch();
  }
  app.disableAutomaticUpdateChecksForTesting();
  app.main();
  await t.pump();
}

Future<void> freshInstall(WidgetTester t) async {
  await launchApp(t, beforeLaunch: () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await prefs.setBool('fam_review_done', true);
  });
  final gateReady = await waitFor(
      t, () => find.text('ورود با کد دعوت').evaluate().isNotEmpty,
      maxSec: 60);
  final diagnostic = await inviteUiDiagnostic(t);
  expect(gateReady, isTrue,
      reason: 'درگاه دعوت باید پس از نصب تازه دیده شود ($diagnostic)');
}

Future<void> loginWith(WidgetTester t, String code) async {
  final fields = find.byType(TextField);
  final diagnostic = await inviteUiDiagnostic(t);
  expect(fields, findsOneWidget,
      reason: 'ورودی کد دعوت باید دقیقاً یک فیلد داشته باشد ($diagnostic)');
  expect(find.text('ورود با کد دعوت'), findsOneWidget,
      reason: 'دکمهٔ ورود با کد دعوت باید پیش از ثبت کد دیده شود ($diagnostic)');
  await t.enterText(fields.first, code);
  await wait(t, 1);
  await t.tap(find.text('ورود با کد دعوت'));
  await wait(t, 8);
  final afterSubmit = await inviteUiDiagnostic(t);
  debugPrint('[AUTH-DIAG] invite post-submit: $afterSubmit');
}

Future<bool> waitForHome(WidgetTester t) {
  return waitFor(
      t,
      () =>
          find.byType(BottomNavigationBar).evaluate().isNotEmpty ||
          find.textContaining('درود').evaluate().isNotEmpty ||
          find.textContaining('دسترسی سریع').evaluate().isNotEmpty,
      maxSec: 45);
}

/// Reports generic UI and authentication flags only. Never logs invitation
/// codes, identity values, or private person details from the encrypted data.
Future<String> inviteUiDiagnostic(WidgetTester t) async {
  final prefs = await SharedPreferences.getInstance();
  final hasText = (String value) =>
      find.textContaining(value).evaluate().isNotEmpty;
  final identityStored = (prefs.getString('my_id') ?? '').isNotEmpty;
  final unlocked = prefs.getBool('unlocked') == true;
  return 'unlocked=$unlocked, identityStored=$identityStored, '
      'inviteField=${find.byType(TextField).evaluate().isNotEmpty}, '
      'inviteButton=${find.text('ورود با کد دعوت').evaluate().isNotEmpty}, '
      'blocked=${hasText('این دستگاه توسط مدیر مسدود شده است')}, '
      'invalidCode=${hasText('کد دعوت معتبر نیست')}, '
      'outsideLineage=${hasText('ورود فقط از خط پدری مجاز است')}, '
      'emptyCode=${hasText('کد دعوت را وارد کنید')}, '
      'welcome=${hasText('خوش آمدید! ورود با موفقیت انجام شد')}, '
      'busy=${find.byType(CircularProgressIndicator).evaluate().isNotEmpty}, '
      'homeShell=${find.byType(app.HomeShell).evaluate().isNotEmpty}, '
      'homeNavigation=${find.byType(BottomNavigationBar).evaluate().isNotEmpty}';
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('fam_review_done', true);
    final prev = FlutterError.onError;
    FlutterError.onError = (details) {
      final msg = details.exception.toString();
      if (msg.contains('setState() called after dispose') ||
          msg.contains('no longer appears in') ||
          msg.contains('A Timer is still pending')) {
        return;
      }
      prev?.call(details);
    };
  });

  testWidgets('نقش عضو: ورود احمد بگ بدون دسترسی به پنل مدیریت',
      (t) async {
    await freshInstall(t);
    expect(find.text('ورود با کد دعوت'), findsOneWidget,
        reason: 'درگاه دعوت باید پیش از آزمون ورود عضو دیده شود');
    await loginWith(t, 'MUG2Y-ADMIN-BQM3-CQF885');
    final home = await waitForHome(t);
    final diagnostic = await inviteUiDiagnostic(t);
    expect(home, isTrue,
        reason: 'خانه باید بعد از ورود عضو دیده شود ($diagnostic)');
    expect(find.textContaining('احمد'), findsWidgets,
        reason: 'سلام باید نام عضو را نشان دهد');
    await t.tap(find.byIcon(Icons.grid_view_rounded).first);
    await wait(t, 3);
    expect(find.textContaining('پنل مدیریت'), findsNothing,
        reason: 'عضو عادی نباید پنل مدیریت ببیند');
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('برنامه باز می‌شود (درگاه امن یا خانه)', (t) async {
    await launchApp(t);
    final ok = await waitFor(t, () =>
        find.textContaining('بگ‌زاده‌های بانه').evaluate().isNotEmpty ||
        find.textContaining('کد دعوت').evaluate().isNotEmpty ||
        find.byType(BottomNavigationBar).evaluate().isNotEmpty);
    expect(ok, isTrue, reason: 'صفحه‌ی برنامه باید نمایش داده شود');
  });

  testWidgets('ورود با کد دعوت', (t) async {
    await freshInstall(t);
    await waitFor(t, () =>
        find.byType(TextField).evaluate().isNotEmpty ||
        find.byType(BottomNavigationBar).evaluate().isNotEmpty);
    await tryLogin(t);
    final home = await waitFor(t, () =>
        find.byType(BottomNavigationBar).evaluate().isNotEmpty ||
        find.textContaining('دسترسی سریع').evaluate().isNotEmpty);
    final diagnostic = await inviteUiDiagnostic(t);
    expect(home, isTrue,
        reason: 'پس از ورود، خانه باید دیده شود ($diagnostic)');
  });

  testWidgets('نوار پیمایش و گفتگو', (t) async {
    await launchApp(t);
    await waitFor(t, () =>
        find.byType(TextField).evaluate().isNotEmpty ||
        find.byType(BottomNavigationBar).evaluate().isNotEmpty);
    await tryLogin(t);
    expect(find.byType(BottomNavigationBar).evaluate(), isNotEmpty);
    final chatIcon = find.byIcon(Icons.forum_rounded);
    if (chatIcon.evaluate().isNotEmpty) {
      await t.tap(chatIcon.first);
      await wait(t, 3);
      expect(find.textContaining('گفتگوی').evaluate(), isNotEmpty,
          reason: 'صفحه‌ی گفتگو باید باز شود');
    }
  });

  testWidgets('جستجو سالم است', (t) async {
    await launchApp(t);
    await waitFor(t, () =>
        find.byType(TextField).evaluate().isNotEmpty ||
        find.byType(BottomNavigationBar).evaluate().isNotEmpty);
    await tryLogin(t);
    final searchIcon = find.byIcon(Icons.search_rounded);
    if (searchIcon.evaluate().isNotEmpty) {
      await t.tap(searchIcon.first);
      await wait(t, 3);
      expect(find.textContaining('جستجو').evaluate(), isNotEmpty,
          reason: 'صفحه‌ی جستجو باید باز شود');
    }
  });

  testWidgets('نقش مدیر: ورود با کد مدیر، دسترسی به پنل و شورا', (t) async {
    await freshInstall(t);
    await loginWith(t, 'I9I3B-ADMIN-BQM3-W96QG9');
    final home = await waitForHome(t);
    final diagnostic = await inviteUiDiagnostic(t);
    expect(home, isTrue,
        reason: 'خانه باید بعد از ورود مدیر دیده شود ($diagnostic)');
    expect(find.textContaining('رضا'), findsWidgets,
        reason: 'سلام باید نام مدیر را نشان دهد');
    await t.tap(find.byIcon(Icons.grid_view_rounded).first);
    await wait(t, 3);
    expect(find.textContaining('پنل مدیریت'), findsWidgets,
        reason: 'مدیر باید به پنل مدیریت دسترسی داشته باشد');
    expect(find.textContaining('داشبورد شورا'), findsWidgets,
        reason: 'مدیر باید داشبورد شورا را ببیند');
  }, timeout: const Timeout(Duration(minutes: 8)));

  testWidgets('نقش غیرعضو: کد فرد خارج از نسل رد می‌شود', (t) async {
    await freshInstall(t);
    await loginWith(t, 'MVDU1-ADMIN-BQM3-NURXZL');
    final rejected = await waitFor(
        t,
        () =>
            find.textContaining('ورود فقط از خط پدری مجاز است').evaluate().isNotEmpty,
        maxSec: 30);
    expect(rejected, isTrue,
        reason: 'کد غیرنسلی باید با پیام رد شدن مواجه شود');
    expect(find.byType(BottomNavigationBar).evaluate(), isEmpty,
        reason: 'با کد ردشده نباید وارد خانه شد');
  }, timeout: const Timeout(Duration(minutes: 8)));

  testWidgets('کد دعوت نامعتبر رد می‌شود', (t) async {
    await freshInstall(t);
    await loginWith(t, 'AAAAA-AAAAAA');
    final bad = await waitFor(
        t,
        () => find.textContaining('کد دعوت معتبر نیست').evaluate().isNotEmpty,
        maxSec: 30);
    expect(bad, isTrue, reason: 'کد نامعتبر باید پیام خطا نشان دهد');
  }, timeout: const Timeout(Duration(minutes: 8)));

  testWidgets('احراز هویت پله‌به‌پله: از نام تا فاز سؤالات', (t) async {
    debugPrint('[WIZARD-DIAG] fresh-install-start');
    await freshInstall(t);
    debugPrint('[WIZARD-DIAG] fresh-install-ready');
    final entry = find.text('احراز هویت پله‌به‌پله (بدون کد)');
    final hasEntry = await waitFor(t, () => entry.evaluate().isNotEmpty);
    expect(hasEntry, isTrue, reason: 'دکمهٔ احراز هویت باید در درگاه باشد');
    debugPrint('[WIZARD-DIAG] entry-visible');
    await t.ensureVisible(entry.first);
    await wait(t, 1);
    debugPrint('[WIZARD-DIAG] open-tap-start');
    await t.tap(entry.first);
    await wait(t, 2);
    debugPrint('[WIZARD-DIAG] open-tap-done');
    expect(find.text('🪪 احراز هویت پله‌به‌پله'), findsOneWidget,
        reason: 'صفحهٔ احراز هویت باید باز شود');
    expect(find.text('نام شما چیست؟'), findsOneWidget,
        reason: 'گام اول (نام) باید نمایش داده شود');
    expect(find.textContaining('گام 1 از'), findsOneWidget);

    // توجه: فیلد درگاه هم در درخت هست — از آخرین TextField استفاده می‌شود
    debugPrint('[WIZARD-DIAG] name-submit-start');
    await t.enterText(find.byType(TextField).last, 'رضا');
    await t.tap(find.text('تأیید و ادامه'));
    await wait(t, 1);
    debugPrint('[WIZARD-DIAG] name-submit-done');
    expect(find.text('فامیلی شما چیست؟'), findsOneWidget,
        reason: 'گام دوم (فامیلی) باید باز شود');
    expect(find.textContaining('افراد منطبق'), findsOneWidget);
    expect(find.text('عراقی هستم و فامیلی ندارم (رد شود)'), findsOneWidget);

    debugPrint('[WIZARD-DIAG] surname-submit-start');
    await t.enterText(find.byType(TextField).last, 'احمدی');
    await t.tap(find.text('تأیید و ادامه'));
    await wait(t, 1);
    debugPrint('[WIZARD-DIAG] surname-submit-done');
    expect(find.text('نام پدر شما چیست؟'), findsOneWidget,
        reason: 'گام سوم (نام پدر) باید باز شود');

    debugPrint('[WIZARD-DIAG] father-submit-start');
    await t.enterText(find.byType(TextField).last, 'ظاهر بگ احمدی');
    await t.tap(find.text('تأیید و ادامه'));
    await wait(t, 1);
    debugPrint('[WIZARD-DIAG] father-submit-done');
    expect(find.textContaining('یافت نشد').evaluate(), isEmpty,
        reason: 'نام پدر باید با داده منطبق باشد');
    final atGf = find.text('نام پدربزرگ پدری شما چیست؟').evaluate().isNotEmpty;
    final skipped = find.textContaining('این مورد در شجره ثبت نشده').evaluate().isNotEmpty;
    expect(atGf || skipped, isTrue,
        reason: 'گام پدربزرگ یا پیام ردگیری باید بیاید');
    if (atGf && find.byType(TextField).evaluate().isNotEmpty) {
      await t.enterText(find.byType(TextField).last, 'محمد بگ دارینه');
      debugPrint('[WIZARD-DIAG] grandfather-submit-start');
      await t.tap(find.text('تأیید و ادامه'));
      await wait(t, 1);
      debugPrint('[WIZARD-DIAG] grandfather-submit-done');
      expect(find.textContaining('یافت نشد').evaluate(), isEmpty,
          reason: 'نام پدربزرگ باید با داده منطبق باشد');
    } else if (skipped) {
      await t.tap(find.text('گام بعد'));
      await wait(t, 1);
    }
    final beyond = await waitFor(t, () =>
        find.textContaining('هویت شما پیدا شد').evaluate().isNotEmpty ||
        find.textContaining('نام مادر شما چیست؟').evaluate().isNotEmpty ||
        find.textContaining('نام همسر شما چیست؟').evaluate().isNotEmpty ||
        find.textContaining('اصلیت یا محله‌ی شما چیست؟').evaluate().isNotEmpty ||
        find.textContaining('این مورد در شجره ثبت نشده').evaluate().isNotEmpty);
    expect(beyond, isTrue,
        reason: 'بعد از گام پدربزرگ باید به سؤالات یا گام تکمیلی برسیم');
  }, timeout: const Timeout(Duration(minutes: 8)));

  testWidgets('تنظیمات نوتیفیکیشن: باز شدن از بیشتر و تغییر سوییچ', (t) async {
    await freshInstall(t);
    await loginWith(t, 'I9I3B-ADMIN-BQM3-W96QG9');
    final home = await waitForHome(t);
    final diagnostic = await inviteUiDiagnostic(t);
    expect(home, isTrue,
        reason: 'خانه باید بعد از ورود دیده شود ($diagnostic)');
    await t.tap(find.byIcon(Icons.grid_view_rounded).first);
    await wait(t, 2);
    expect(find.text('⚙️ بیشتر'), findsOneWidget,
        reason: 'صفحهٔ بیشتر باید باز شود');
    final item = find.text('صدا و نوتیفیکیشن');
    expect(item.evaluate().isNotEmpty, isTrue,
        reason: 'آیتم نوتیفیکیشن باید در بیشتر باشد');
    await t.ensureVisible(item.first);
    await wait(t, 1);
    await t.tap(item.first);
    await wait(t, 2);
    expect(find.text('🔔 صدا و نوتیفیکیشن'), findsOneWidget,
        reason: 'صفحهٔ صدا و نوتیفیکیشن باید باز شود');
    expect(find.text('دریافت نوتیفیکیشن').evaluate().isNotEmpty, isTrue);
    expect(find.text('صدای اعلان').evaluate().isNotEmpty, isTrue);
    List<bool> snap() => find.byType(Switch)
        .evaluate()
        .map((e) => (e.widget as Switch).value ?? false)
        .toList();
    final before = snap();
    expect(before, isNotEmpty, reason: 'سوییچی باید در صفحه باشد');
    await t.tap(find.text('دریافت نوتیفیکیشن').first);
    await wait(t, 2);
    final after = snap();
    expect(after, isNot(before),
        reason: 'با ضربه روی سوییچ، مقدار باید تغییر کند');
  }, timeout: const Timeout(Duration(minutes: 8)));

  testWidgets('گفتگو: هدر و کانال‌های پیش‌فرض', (t) async {
    await freshInstall(t);
    await loginWith(t, 'I9I3B-ADMIN-BQM3-W96QG9');
    final home = await waitForHome(t);
    final diagnostic = await inviteUiDiagnostic(t);
    expect(home, isTrue,
        reason: 'خانه باید بعد از ورود دیده شود ($diagnostic)');
    await t.tap(find.byIcon(Icons.forum_rounded).first);
    await wait(t, 2);
    expect(find.text('گفتگوی خانواده'), findsOneWidget,
        reason: 'هدر صفحهٔ گفتگو باید دیده شود');
    final pubOk =
        await waitFor(t, () => find.text('عمومی طایفه').evaluate().isNotEmpty);
    expect(pubOk, isTrue, reason: 'کانال عمومی باید در نوار کانال‌ها باشد');
    expect(find.text('چت شخصی').evaluate().isNotEmpty, isTrue,
        reason: 'تب چت شخصی باید باشد');
  }, timeout: const Timeout(Duration(minutes: 8)));

  testWidgets('دعوت عضو جدید: باز شدن و جستجوی فرد', (t) async {
    await freshInstall(t);
    await loginWith(t, 'I9I3B-ADMIN-BQM3-W96QG9');
    final home = await waitForHome(t);
    expect(home, isTrue, reason: 'خانه باید دیده شود');
    await t.tap(find.byIcon(Icons.grid_view_rounded).first);
    await wait(t, 2);
    final item = find.text('دعوت عضو جدید');
    await t.scrollUntilVisible(item, 400,
        scrollable: find.byType(Scrollable).last);
    await wait(t, 1);
    expect(item.evaluate().isNotEmpty, isTrue,
        reason: 'آیتم دعوت باید در بیشتر باشد');
    await t.ensureVisible(item.first);
    await wait(t, 1);
    await t.tap(item.first);
    await wait(t, 2);
    expect(find.textContaining('نام بستگانی را که می‌خواهید دعوت کنید جستجو کنید و برایش کد دعوت بسازید').evaluate().isNotEmpty, isTrue,
        reason: 'راهنمای صفحهٔ دعوت باید دیده شود');
    expect(find.textContaining('نام فرد مورد نظر را بنویسید').evaluate().isNotEmpty, isTrue,
        reason: 'حالت خالی جستجو باید نمایش داده شود');
    await t.enterText(find.byType(TextField).last, 'احمد بگ');
    await wait(t, 1);
    final found = await waitFor(t, () =>
        find.textContaining('نام فرد مورد نظر را بنویسید').evaluate().isEmpty &&
        find.textContaining('احمد بگ').evaluate().isNotEmpty);
    expect(found, isTrue,
        reason: 'جستجو باید فهرست نتیجه را جایگزین حالت خالی کند');
  }, timeout: const Timeout(Duration(minutes: 8)));

  testWidgets('نشست‌های فعال: باز شدن از بیشتر و نمایش نشست', (t) async {
    await freshInstall(t);
    await loginWith(t, 'I9I3B-ADMIN-BQM3-W96QG9');
    final home = await waitForHome(t);
    expect(home, isTrue, reason: 'خانه باید دیده شود');
    await t.tap(find.byIcon(Icons.grid_view_rounded).first);
    await wait(t, 2);
    final item = find.text('نشست‌های فعال (امنیت)');
    await t.scrollUntilVisible(item, 400,
        scrollable: find.byType(Scrollable).last);
    await wait(t, 1);
    expect(item.evaluate().isNotEmpty, isTrue,
        reason: 'آیتم نشست‌ها باید در بیشتر باشد');
    await t.ensureVisible(item.first);
    await wait(t, 1);
    await t.tap(item.first);
    await wait(t, 2);
    expect(find.text('🔐 نشست‌های فعال'), findsOneWidget,
        reason: 'صفحهٔ نشست‌های فعال باید باز شود');
    final loaded = await waitFor(t, () => find
            .textContaining('اطلاع به مدیر درباره‌ی نشست‌های من')
            .evaluate()
            .isNotEmpty,
        maxSec: 90);
    expect(loaded, isTrue,
        reason: 'پس از بارگذاری، دکمهٔ گزارش نشست باید دیده شود');
    final anyRow = find.textContaining('sdk_phone').evaluate().isNotEmpty ||
        find.textContaining('هنوز نشستی ثبت نشده است.').evaluate().isNotEmpty;
    expect(anyRow, isTrue, reason: 'لیست نشست یا حالت خالی باید دیده شود');
  }, timeout: const Timeout(Duration(minutes: 8)));

  testWidgets('خروج از حساب: دیالوگ و بازگشت به درگاه', (t) async {
    await freshInstall(t);
    await loginWith(t, 'I9I3B-ADMIN-BQM3-W96QG9');
    final home = await waitForHome(t);
    final diagnostic = await inviteUiDiagnostic(t);
    expect(home, isTrue, reason: 'خانه باید دیده شود ($diagnostic)');
    await t.tap(find.byIcon(Icons.grid_view_rounded).first);
    await wait(t, 2);
    expect(find.text('⚙️ بیشتر'), findsOneWidget);
    final tile = find.text('خروج از حساب');
    await t.scrollUntilVisible(tile, 400,
        scrollable: find.byType(Scrollable).last);
    await wait(t, 1);
    expect(tile.evaluate().isNotEmpty, isTrue,
        reason: 'آیتم خروج باید در بیشتر باشد');
    await t.ensureVisible(tile.first);
    await wait(t, 1);
    await t.tap(tile.first);
    await wait(t, 2);
    expect(find.text('خروج از حساب'), findsWidgets,
        reason: 'دیالوگ تأیید خروج باید باز شود');
    await t.tap(find.text('خروج'));
    final back = await waitFor(t, () =>
        find.text('احراز هویت پله‌به‌پله (بدون کد)').evaluate().isNotEmpty &&
        find.byType(TextField).evaluate().isNotEmpty,
        maxSec: 60);
    expect(back, isTrue,
        reason: 'بعد از خروج باید به درگاه ورود برگردیم');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
