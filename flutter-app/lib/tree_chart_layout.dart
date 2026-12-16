import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color, HSLColor;

double _maxDouble(double first, double second) =>
    math.max(first, second).toDouble();
double _minDouble(double first, double second) =>
    math.min(first, second).toDouble();

/// Relationship kinds used by the chart connector router.
enum TreeChartLinkKind { parent, partner, sibling }

@immutable
class TreeChartLink {
  final String from;
  final String to;
  final TreeChartLinkKind kind;
  final bool proposed;
  final String branchKey;

  const TreeChartLink({
    required this.from,
    required this.to,
    required this.kind,
    this.proposed = false,
    this.branchKey = '',
  });
}

/// An orthogonal polyline to draw behind the chart cards.
@immutable
class TreeChartRoute {
  final List<Offset> points;
  final TreeChartLinkKind kind;
  final bool dashed;
  final String branchKey;

  const TreeChartRoute({
    required this.points,
    required this.kind,
    this.dashed = false,
    this.branchKey = '',
  });
}

/// Routes parent links through shared family buses, rather than drawing a
/// separate diagonal curve for every parent/child pair. Siblings with the
/// same visible parents share one trunk and one child rail, as in a standard
/// family-tree chart.
/// Assigns a distinct, deterministic color to each visible relationship branch.
/// Families sharing the same recorded parent set share a color; unrelated
/// parent sets and lateral links receive different hues.
class TreeChartBranchPalette {
  const TreeChartBranchPalette._();

  static Map<String, Color> forRoutes(Iterable<TreeChartRoute> routes) {
    final keys = routes
        .map((route) => route.branchKey)
        .where((key) => key.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (keys.isEmpty) return const <String, Color>{};

    final count = keys.length;
    return <String, Color>{
      for (var index = 0; index < count; index++)
        keys[index]: HSLColor.fromAHSL(
          1,
          (205 + index * 360 / count) % 360,
          0.72,
          0.40,
        ).toColor(),
    };
  }
}

class TreeChartLinkRouter {
  const TreeChartLinkRouter._();

  static List<TreeChartRoute> route({
    required Map<String, Rect> cards,
    required List<TreeChartLink> links,
  }) {
    final routes = <TreeChartRoute>[];
    final parentEdgesByChild = <String, List<TreeChartLink>>{};
    final lateralEdges = <TreeChartLink>[];

    for (final link in links) {
      if (!cards.containsKey(link.from) || !cards.containsKey(link.to)) {
        continue;
      }
      if (link.kind == TreeChartLinkKind.parent) {
        parentEdgesByChild.putIfAbsent(link.to, () => []).add(link);
      } else {
        lateralEdges.add(link);
      }
    }

    final families = <String, _ParentFamily>{};
    final fallbackParentEdges = <_FallbackParentEdge>[];
    for (final entry in parentEdgesByChild.entries) {
      final parentIds = entry.value.map((link) => link.from).toSet().toList()
        ..sort();
      if (parentIds.isEmpty) continue;
      final childRect = cards[entry.key]!;
      final parentBottom =
          parentIds.map((id) => cards[id]!.bottom).reduce(_maxDouble);
      final familyKey =
          '${parentIds.join('\u001f')}@${parentBottom.round()}:${childRect.top.round()}';
      final family = families.putIfAbsent(
        familyKey,
        () => _ParentFamily(parentIds),
      );
      family.children[entry.key] = List<TreeChartLink>.from(entry.value);
    }

    // Families in the same pair of generations receive separate connector
    // lanes in the open gap, so one family's horizontal rail cannot be
    // mistaken for another family's relationship.
    final laneGroups = <String, List<_ParentFamily>>{};
    for (final family in families.values) {
      final parentRects = family.parentIds.map((id) => cards[id]!).toList();
      final childRects = family.children.keys.map((id) => cards[id]!).toList();
      final parentBottom =
          parentRects.map((rect) => rect.bottom).reduce(_maxDouble);
      final childTop = childRects.map((rect) => rect.top).reduce(_minDouble);
      if (childTop <= parentBottom + 1) {
        final branchKey = _parentBranchKey(family.parentIds);
        fallbackParentEdges.addAll(
          family.children.values.expand(
            (edges) =>
                edges.map((edge) => _FallbackParentEdge(edge, branchKey)),
          ),
        );
        continue;
      }
      final gapKey = '${parentBottom.round()}:${childTop.round()}';
      laneGroups.putIfAbsent(gapKey, () => []).add(family);
    }

    for (final group in laneGroups.values) {
      group.sort((a, b) {
        final byCenter = a.centerX(cards).compareTo(b.centerX(cards));
        return byCenter != 0 ? byCenter : a.key.compareTo(b.key);
      });
      final parentBottom = group
          .map((family) => family.parentIds
              .map((id) => cards[id]!.bottom)
              .reduce(_maxDouble))
          .reduce(_maxDouble);
      final childTop = group
          .map((family) => family.children.keys
              .map((id) => cards[id]!.top)
              .reduce(_minDouble))
          .reduce(_minDouble);
      final gap = childTop - parentBottom;
      final safeInset = math.min(10.0, gap / 3).toDouble();
      final minLaneY = parentBottom + safeInset;
      final maxLaneY = childTop - safeInset;
      final maxOffset = math.max(0.0, (maxLaneY - minLaneY) / 2).toDouble();
      final spacing = group.length <= 1
          ? 0.0
          : math.min(10.0, (2 * maxOffset) / (group.length - 1)).toDouble();

      for (var index = 0; index < group.length; index++) {
        final family = group[index];
        final parentRects = family.parentIds.map((id) => cards[id]!).toList();
        final childRects =
            family.children.keys.map((id) => cards[id]!).toList();
        final familyParentBottom =
            parentRects.map((rect) => rect.bottom).reduce(_maxDouble);
        final familyChildTop =
            childRects.map((rect) => rect.top).reduce(_minDouble);
        final centerLane = (familyParentBottom + familyChildTop) / 2;
        final laneY = (centerLane + (index - (group.length - 1) / 2) * spacing)
            .clamp(familyParentBottom + safeInset, familyChildTop - safeInset)
            .toDouble();

        final familyLinks =
            family.children.values.expand((edges) => edges).toList();
        // Shared portions are marked proposed if any path using the bus is a
        // draft, so an unverified relationship is never visually made solid.
        final busDashed = familyLinks.any((link) => link.proposed);
        for (final parentId in family.parentIds) {
          final parentRect = cards[parentId]!;
          final parentLinks =
              familyLinks.where((link) => link.from == parentId);
          if (parentLinks.isEmpty) continue;
          routes.add(TreeChartRoute(
            points: <Offset>[
              Offset(parentRect.center.dx, parentRect.bottom),
              Offset(parentRect.center.dx, laneY),
            ],
            kind: TreeChartLinkKind.parent,
            dashed: parentLinks.any((link) => link.proposed),
            branchKey: _parentBranchKey(family.parentIds),
          ));
        }

        final familyXs = <double>[
          ...parentRects.map((rect) => rect.center.dx),
          ...childRects.map((rect) => rect.center.dx),
        ];
        final minX = familyXs.reduce(_minDouble);
        final maxX = familyXs.reduce(_maxDouble);
        if (maxX - minX > 0.5) {
          routes.add(TreeChartRoute(
            points: <Offset>[Offset(minX, laneY), Offset(maxX, laneY)],
            kind: TreeChartLinkKind.parent,
            dashed: busDashed,
            branchKey: _parentBranchKey(family.parentIds),
          ));
        }

        final children = family.children.keys.toList()
          ..sort((a, b) => cards[a]!.center.dx.compareTo(cards[b]!.center.dx));
        for (final childId in children) {
          final childRect = cards[childId]!;
          final childLinks = family.children[childId]!;
          routes.add(TreeChartRoute(
            points: <Offset>[
              Offset(childRect.center.dx, laneY),
              Offset(childRect.center.dx, childRect.top),
            ],
            kind: TreeChartLinkKind.parent,
            dashed: childLinks.any((link) => link.proposed),
            branchKey: _parentBranchKey(family.parentIds),
          ));
        }
      }
    }

    for (final fallback in fallbackParentEdges) {
      final link = fallback.link;
      routes.add(_routeBetweenCards(
        cards[link.from]!,
        cards[link.to]!,
        link.kind,
        link.proposed,
        fallback.branchKey,
      ));
    }
    for (final link in lateralEdges) {
      routes.add(_routeBetweenCards(
        cards[link.from]!,
        cards[link.to]!,
        link.kind,
        link.proposed,
        _linkBranchKey(link),
      ));
    }
    return routes;
  }

  static TreeChartRoute _routeBetweenCards(
    Rect first,
    Rect second,
    TreeChartLinkKind kind,
    bool proposed,
    String branchKey,
  ) {
    if ((first.center.dy - second.center.dy).abs() < 1) {
      final left = first.center.dx <= second.center.dx ? first : second;
      final right = first.center.dx <= second.center.dx ? second : first;
      return TreeChartRoute(
        points: <Offset>[
          Offset(left.right, left.center.dy),
          Offset(right.left, right.center.dy),
        ],
        kind: kind,
        dashed: proposed,
        branchKey: branchKey,
      );
    }

    final upper = first.center.dy <= second.center.dy ? first : second;
    final lower = first.center.dy <= second.center.dy ? second : first;
    final start = Offset(upper.center.dx, upper.bottom);
    final end = Offset(lower.center.dx, lower.top);
    final middleY = (start.dy + end.dy) / 2;
    return TreeChartRoute(
      points: <Offset>[
        start,
        Offset(start.dx, middleY),
        Offset(end.dx, middleY),
        end,
      ],
      kind: kind,
      dashed: proposed,
      branchKey: branchKey,
    );
  }
}

class _FallbackParentEdge {
  final TreeChartLink link;
  final String branchKey;

  const _FallbackParentEdge(this.link, this.branchKey);
}

String _parentBranchKey(Iterable<String> parentIds) {
  final sorted = parentIds.toList()..sort();
  return 'parent:${sorted.join('\u001f')}';
}

String _linkBranchKey(TreeChartLink link) {
  if (link.branchKey.isNotEmpty) return link.branchKey;
  final endpoints = <String>[link.from, link.to]..sort();
  return '${link.kind.name}:${endpoints.join('\u001f')}';
}

class _ParentFamily {
  final List<String> parentIds;
  final Map<String, List<TreeChartLink>> children = {};

  _ParentFamily(this.parentIds);

  String get key => '${parentIds.join('|')}|${children.keys.toList()..sort()}';

  double centerX(Map<String, Rect> cards) {
    final xs = <double>[
      ...parentIds.map((id) => cards[id]!.center.dx),
      ...children.keys.map((id) => cards[id]!.center.dx),
    ];
    return xs.reduce((a, b) => a + b) / xs.length;
  }
}
