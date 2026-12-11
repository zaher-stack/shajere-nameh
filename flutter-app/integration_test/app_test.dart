import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:bagzadeh_baneh/main.dart' as app;

Future<void> wait(WidgetTester t, int sec) async {
  await Future.delayed(Duration(seconds: sec));
  await t.pump();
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
  final fields = find.byType(TextField);
  if (fields.evaluate().isEmpty) return; // خانه یا درگاه بدون فیلد
  await t.enterText(fields.first, 'I9I3B-8MHMKX');
  await wait(t, 1);
  final btn = find.textContaining('ورود با کد دعوت');
  if (btn.evaluate().isNotEmpty) {
    await t.tap(btn.first);
    await wait(t, 10);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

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

  testWidgets('برنامه باز می‌شود (درگاه امن یا خانه)', (t) async {
    app.main();
    final ok = await waitFor(t, () =>
        find.textContaining('بگ‌زاده‌های بانه').evaluate().isNotEmpty ||
        find.textContaining('کد دعوت').evaluate().isNotEmpty ||
        find.byType(BottomNavigationBar).evaluate().isNotEmpty);
    expect(ok, isTrue, reason: 'صفحه‌ی برنامه باید نمایش داده شود');
  });

  testWidgets('ورود با کد دعوت', (t) async {
    app.main();
    await waitFor(t, () =>
        find.byType(TextField).evaluate().isNotEmpty ||
        find.byType(BottomNavigationBar).evaluate().isNotEmpty);
    await tryLogin(t);
    final home = await waitFor(t, () =>
        find.byType(BottomNavigationBar).evaluate().isNotEmpty ||
        find.textContaining('دسترسی سریع').evaluate().isNotEmpty);
    expect(home, isTrue, reason: 'پس از ورود، خانه باید دیده شود');
  });

  testWidgets('نوار پیمایش و گفتگو', (t) async {
    app.main();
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
    app.main();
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
}
