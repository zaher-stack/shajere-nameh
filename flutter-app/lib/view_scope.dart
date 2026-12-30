import 'package:flutter/material.dart';

class ViewScope extends InheritedWidget {
  final void Function(Widget view) push;
  final VoidCallback pop;
  final VoidCallback? goToHome;
  final VoidCallback? goToMoreMenu;
  /// رفتن مستقیم به تب گفتگو (index=1) — برای دکمه‌های «گفت گو»
  /// `uid` غیرخالی یعنی پس از رفتن به تب گفتگو، DM با این کاربر باز شود.
  final void Function(String? uid)? goToChat;
  /// بازکردن مستقیم گفتگوی خصوصی بدون تب اصلی (fallback برای زمانی که
  /// `goToChat` در دسترس نیست). توسط app در startup تنظیم می‌شود.
  final void Function(String uid)? openChatDirect;
  final int depth;

  const ViewScope({
    super.key,
    required this.push,
    required this.pop,
    this.goToHome,
    this.goToMoreMenu,
    this.goToChat,
    this.openChatDirect,
    this.depth = 0,
    required super.child,
  });

  static ViewScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ViewScope>();
  }

  @override
  bool updateShouldNotify(ViewScope oldWidget) => true;
}

void openView(BuildContext context, Widget view) {
  final scope = ViewScope.maybeOf(context);
  if (scope != null) {
    scope.push(view);
  } else {
    Navigator.push(context, MaterialPageRoute(builder: (_) => view));
  }
}

/// رفتن به تب گفتگو و بازکردن مستقیم گفتگوی خصوصی با کاربر `uid`.
/// به‌جای push یک ChatScreen مجزا، تب گفتگوی اصلی را تست می‌کند تا
/// دکمه «گفت گو» مستقیم و بی‌درنگ وارد مکالمه شود.
/// NOTE: fallback push مستقیم از call site (person_screen) انجام می‌شود.
void goToChatDm(BuildContext context, String uid) {
  final scope = ViewScope.maybeOf(context);
  if (scope != null && scope.goToChat != null) {
    scope.goToChat!(uid);
    return;
  }
  // Fallback: وقتی تب گفتگو در دسترس نیست (ViewScope بدون goToChat یا
  // خارج از نوار تب)، مستقیم گفتگوی خصوصی را push کن تا دکمه «گفت گو»
  // از منو بی‌درنگ و با عکس‌العمل وارد مکالمه شود.
  scope?.openChatDirect?.call(uid);
}

void backView(BuildContext context) {
  final scope = ViewScope.maybeOf(context);
  if (scope != null) {
    scope.pop();
  } else {
    Navigator.pop(context);
  }
}
