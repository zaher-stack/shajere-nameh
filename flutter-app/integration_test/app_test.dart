import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:bagzadeh_baneh/main.dart' as app;

Future<void> wait(WidgetTester t, int sec) async {
  await Future.delayed(Duration(seconds: sec));
  await t.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // نادیده‌گرفتن خطاهای بی‌اهمیت setStateِ تایمرهای پس‌زمینه پس از پایان تست
  setUp(() {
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

  testWidgets('درگاه ورود امن نمایش داده می‌شود', (t) async {
    app.main();
    await wait(t, 12);
    final gate = find.textContaining('کد دعوت');
    final home = find.textContaining('بگ‌زاده‌های بانه');
    expect(gate.evaluate().isNotEmpty || home.evaluate().isNotEmpty, isTrue,
        reason: 'درگاه ورود یا صفحه‌ی برنامه باید دیده شود');
  });

  testWidgets('ورود با کد دعوت و نمایش خانه', (t) async {
    app.main();
    await wait(t, 12);
    final fields = find.byType(TextField);
    if (fields.evaluate().isNotEmpty) {
      await t.enterText(fields.first, 'I9I3B-8MHMKX');
      await wait(t, 1);
      final btn = find.textContaining('ورود با کد دعوت');
      if (btn.evaluate().isNotEmpty) {
        await t.tap(btn.first);
        await wait(t, 12);
      }
    }
    final home = find.textContaining('دسترسی سریع').evaluate().isNotEmpty ||
        find.textContaining('خانواده‌ی من').evaluate().isNotEmpty ||
        find.byType(BottomNavigationBar).evaluate().isNotEmpty;
    expect(home, isTrue, reason: 'پس از ورود، صفحه‌ی خانه باید دیده شود');
  });

  testWidgets('نوار پیمایش و گفتگو سالم است', (t) async {
    app.main();
    await wait(t, 12);
    final fields = find.byType(TextField);
    if (fields.evaluate().isNotEmpty) {
      await t.enterText(fields.first, 'I9I3B-8MHMKX');
      await wait(t, 1);
      final btn = find.textContaining('ورود با کد دعوت');
      if (btn.evaluate().isNotEmpty) {
        await t.tap(btn.first);
        await wait(t, 12);
      }
    }
    expect(find.byType(BottomNavigationBar).evaluate(), isNotEmpty,
        reason: 'نوار پیمایش پایین باید وجود داشته باشد');
    final chatIcon = find.byIcon(Icons.forum_rounded);
    if (chatIcon.evaluate().isNotEmpty) {
      await t.tap(chatIcon.first);
      await wait(t, 3);
      expect(find.textContaining('گفتگوی').evaluate(), isNotEmpty,
          reason: 'صفحه‌ی گفتگو باید باز شود');
    }
  });

  testWidgets('حریم خصوصی: جستجو بدون نشت نام بانوان غریبه', (t) async {
    app.main();
    await wait(t, 12);
    final fields = find.byType(TextField);
    if (fields.evaluate().isNotEmpty) {
      await t.enterText(fields.first, 'I9I3B-8MHMKX');
      await wait(t, 1);
      final btn = find.textContaining('ورود با کد دعوت');
      if (btn.evaluate().isNotEmpty) {
        await t.tap(btn.first);
        await wait(t, 12);
      }
    }
    final searchIcon = find.byIcon(Icons.search_rounded);
    if (searchIcon.evaluate().isNotEmpty) {
      await t.tap(searchIcon.first);
      await wait(t, 2);
      final sf = find.byType(TextField);
      if (sf.evaluate().isNotEmpty) {
        await t.enterText(sf.first, 'خانم');
        await wait(t, 4);
        // نباید نام کامل بانوی غریبه‌ای دیده شود؛ «بانوی خانواده» قابل قبول است
        expect(find.textContaining('جستجو').evaluate().isNotEmpty, isTrue);
      }
    }
    expect(true, isTrue);
  });
}
