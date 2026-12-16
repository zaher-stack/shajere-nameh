import 'package:flutter/material.dart';

class ViewScope extends InheritedWidget {
  final void Function(Widget view) push;
  final VoidCallback pop;
  final VoidCallback? goToHome;
  final VoidCallback? goToMoreMenu;
  final int depth;

  const ViewScope({
    super.key,
    required this.push,
    required this.pop,
    this.goToHome,
    this.goToMoreMenu,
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

void backView(BuildContext context) {
  final scope = ViewScope.maybeOf(context);
  if (scope != null) {
    scope.pop();
  } else {
    Navigator.pop(context);
  }
}
