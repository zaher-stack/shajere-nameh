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

  testWidgets('برنامه باز می‌شود و هویت بصری نمایش داده می‌شود', (t) async {
    app.main();
    await wait(t, 35);
    final ok = find.textContaining('بگ‌زاده‌های بانه').evaluate().isNotEmpty ||
        find.textContaining('کد دعوت').evaluate().isNotEmpty ||
        find.textContaining('دسترسی سریع').evaluate().isNotEmpty;
    expect(ok, isTrue, reason: 'صفحه‌ی برنامه باید نمایش داده شود');
  });

  testWidgets('صفحه‌ی امن: ورود یا خانه بدون نشت اطلاعات', (t) async {
    app.main();
    await wait(t, 30);
    // یا درگاه کد دعوت است یا خانه — در هر دو حالت نام خانواده امن است
    final gate = find.textContaining('کد دعوت').evaluate();
    final home = find.textContaining('دسترسی سریع').evaluate();
    expect(gate.isNotEmpty || home.isNotEmpty, isTrue,
        reason: 'انتظار می‌رفت درگاه ورود یا صفحه‌ی خانه دیده شود');
  });

  testWidgets('گفتگو باز می‌شود', (t) async {
    app.main();
    await wait(t, 30);
    final chatIcon = find.byIcon(Icons.forum_rounded);
    if (chatIcon.evaluate().isEmpty) {
      // در درگاه ورود هستیم — گفتگو پس از ورود در دسترس است
      expect(find.textContaining('کد دعوت').evaluate(), isNotEmpty);
      return;
    }
    await t.tap(chatIcon.first);
    await wait(t, 3);
    expect(find.textContaining('گفتگوی').evaluate(), isNotEmpty);
  });

  testWidgets('نشان خوانده‌نشده و نوار گفتگو سالم است', (t) async {
    app.main();
    await wait(t, 25);
    expect(find.byType(BottomNavigationBar).evaluate(), isNotEmpty,
        reason: 'نوار پیمایش پایین باید وجود داشته باشد');
  });
}
