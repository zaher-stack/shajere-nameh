import 'dart:ui';

import 'package:bagzadeh_baneh/tree_chart_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TreeChartLinkRouter', () {
    test('shares one parent-family bus across siblings without diagonal links',
        () {
      final cards = <String, Rect>{
        'father': const Rect.fromLTWH(0, 0, 100, 60),
        'mother': const Rect.fromLTWH(140, 0, 100, 60),
        'child-a': const Rect.fromLTWH(0, 150, 100, 60),
        'child-b': const Rect.fromLTWH(140, 150, 100, 60),
      };
      final links = <TreeChartLink>[
        for (final parent in <String>['father', 'mother'])
          for (final child in <String>['child-a', 'child-b'])
            TreeChartLink(
              from: parent,
              to: child,
              kind: TreeChartLinkKind.parent,
            ),
      ];

      final routes = TreeChartLinkRouter.route(cards: cards, links: links);
      final parentRoutes = routes
          .where((route) => route.kind == TreeChartLinkKind.parent)
          .toList();

      expect(parentRoutes, hasLength(5),
          reason: 'دو اتصال والد، یک شاخهٔ مشترک و دو شاخهٔ فرزند');
      for (final route in parentRoutes) {
        for (var index = 1; index < route.points.length; index++) {
          final previous = route.points[index - 1];
          final current = route.points[index];
          expect(
            previous.dx == current.dx || previous.dy == current.dy,
            isTrue,
            reason: 'اتصال‌های شجره باید زاویه‌دار و خوانا باشند، نه مورب',
          );
        }
      }
      expect(
        parentRoutes
            .where((route) =>
                route.points.length == 2 &&
                route.points.first.dx == route.points.last.dx)
            .length,
        4,
        reason: 'چهار شاخهٔ عمودی باید به یک خط افقی مشترک برسند',
      );
    });

    test(
        'routes spouse and sibling links orthogonally and ignores missing cards',
        () {
      final cards = <String, Rect>{
        'root': const Rect.fromLTWH(0, 100, 100, 60),
        'spouse': const Rect.fromLTWH(130, 100, 100, 60),
        'sibling': const Rect.fromLTWH(170, 0, 100, 60),
      };
      final routes = TreeChartLinkRouter.route(
        cards: cards,
        links: const <TreeChartLink>[
          TreeChartLink(
            from: 'root',
            to: 'spouse',
            kind: TreeChartLinkKind.partner,
            proposed: true,
          ),
          TreeChartLink(
            from: 'root',
            to: 'sibling',
            kind: TreeChartLinkKind.sibling,
          ),
          TreeChartLink(
            from: 'missing',
            to: 'root',
            kind: TreeChartLinkKind.partner,
          ),
        ],
      );

      expect(routes, hasLength(2),
          reason: 'کارتِ بیرون از نمودار نباید اتصال حدسی تولید کند');
      final spouse = routes
          .singleWhere((route) => route.kind == TreeChartLinkKind.partner);
      final sibling = routes
          .singleWhere((route) => route.kind == TreeChartLinkKind.sibling);
      expect(spouse.dashed, isTrue,
          reason: 'همسر پیشنهادی باید از رابطهٔ ثبت‌شده متمایز بماند');
      expect(sibling.dashed, isFalse);
      for (final route in routes) {
        for (var index = 1; index < route.points.length; index++) {
          final previous = route.points[index - 1];
          final current = route.points[index];
          expect(
            previous.dx == current.dx || previous.dy == current.dy,
            isTrue,
            reason: 'مسیر همسر و خواهر/برادر نباید خط مورب داشته باشد',
          );
        }
      }
    });

    test('uses a safe orthogonal fallback when parent generations overlap', () {
      final cards = <String, Rect>{
        'parent': const Rect.fromLTWH(0, 50, 100, 60),
        'child': const Rect.fromLTWH(120, 80, 100, 60),
      };
      final routes = TreeChartLinkRouter.route(
        cards: cards,
        links: const <TreeChartLink>[
          TreeChartLink(
            from: 'parent',
            to: 'child',
            kind: TreeChartLinkKind.parent,
            proposed: true,
          ),
        ],
      );

      expect(routes, hasLength(1));
      expect(routes.single.dashed, isTrue);
      for (var index = 1; index < routes.single.points.length; index++) {
        final previous = routes.single.points[index - 1];
        final current = routes.single.points[index];
        expect(
          previous.dx == current.dx || previous.dy == current.dy,
          isTrue,
          reason: 'حتی مسیر جایگزین باید فقط قائم/افقی باشد',
        );
      }
    });

    test('keeps unrelated family buses separate and preserves proposed style',
        () {
      final cards = <String, Rect>{
        'father-a': const Rect.fromLTWH(0, 0, 80, 60),
        'mother-a': const Rect.fromLTWH(100, 0, 80, 60),
        'child-a': const Rect.fromLTWH(40, 150, 80, 60),
        'child-a2': const Rect.fromLTWH(140, 150, 80, 60),
        'father-b': const Rect.fromLTWH(300, 0, 80, 60),
        'mother-b': const Rect.fromLTWH(400, 0, 80, 60),
        'child-b': const Rect.fromLTWH(340, 150, 80, 60),
      };
      final links = <TreeChartLink>[
        for (final parent in <String>['father-a', 'mother-a']) ...[
          TreeChartLink(
            from: parent,
            to: 'child-a',
            kind: TreeChartLinkKind.parent,
            proposed: true,
          ),
          TreeChartLink(
            from: parent,
            to: 'child-a2',
            kind: TreeChartLinkKind.parent,
          ),
        ],
        for (final parent in <String>['father-b', 'mother-b'])
          TreeChartLink(
            from: parent,
            to: 'child-b',
            kind: TreeChartLinkKind.parent,
          ),
      ];

      final routes = TreeChartLinkRouter.route(cards: cards, links: links);
      final buses = routes
          .where((route) =>
              route.kind == TreeChartLinkKind.parent &&
              route.points.length == 2 &&
              route.points.first.dy == route.points.last.dy &&
              route.points.first.dx != route.points.last.dx)
          .toList();

      expect(buses, hasLength(2));
      expect(buses[0].points.first.dy, isNot(buses[1].points.first.dy),
          reason: 'خانواده‌های جدا باید در کانال‌های جدا بمانند');
      expect(
        buses.map((route) => route.branchKey).toSet(),
        hasLength(2),
        reason: 'هر خانوادهٔ والدین باید شناسهٔ شاخهٔ مستقل داشته باشد',
      );
      final branchColors = TreeChartBranchPalette.forRoutes(
        routes.where((route) => route.kind == TreeChartLinkKind.parent),
      );
      expect(branchColors.values.toSet(), hasLength(2),
          reason: 'شاخه‌های نامرتبط باید رنگ قابل‌تشخیص و جدا داشته باشند');
      expect(
        buses.map((route) => route.dashed).toList(),
        <bool>[true, false],
        reason: 'خط مشترک خانواده‌ای که شاخهٔ پیشنهادی دارد باید خط‌چین بماند',
      );
      final childA = routes.singleWhere((route) =>
          route.kind == TreeChartLinkKind.parent &&
          route.points.length == 2 &&
          route.points.first.dx == 80 &&
          route.points.last.dx == 80);
      final childA2 = routes.singleWhere((route) =>
          route.kind == TreeChartLinkKind.parent &&
          route.points.length == 2 &&
          route.points.first.dx == 180 &&
          route.points.last.dx == 180);
      expect(childA.dashed, isTrue);
      expect(childA2.dashed, isFalse,
          reason: 'شاخهٔ ثبت‌شده در همان خانواده باید solid باقی بماند');
    });
  });
}
