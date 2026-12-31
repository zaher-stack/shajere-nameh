import 'dart:math' as math;
import 'i18n.dart';
import 'package:flutter/material.dart';

import 'home_navigation.dart';

/// Fast actions shown on the home screen. Keeping the destination typed avoids
/// accidentally sending the family-search shortcut to the adjacent chat tab.
class HomeQuickActions extends StatelessWidget {
  final ValueChanged<HomeTab> onSelectTab;
  final VoidCallback onRelation;
  final VoidCallback onCard;
  final VoidCallback onBook;

  const HomeQuickActions({
    super.key,
    required this.onSelectTab,
    required this.onRelation,
    required this.onCard,
    required this.onBook,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.9,
        children: [
          _tile(
            icon: Icons.search_rounded,
            title: tr('جستجوی خانواده'),
            color: const Color(0xFF2A9D8F),
            onTap: familySearchAction(onSelectTab),
          ),
          _tile(
            customIcon: const SizedBox(
              width: 22,
              height: 22,
              child: CustomPaint(
                painter: _HubIconPainter(Color(0xFFE76F51)),
              ),
            ),
            title: tr('نسبت دو نفر'),
            color: const Color(0xFFE76F51),
            onTap: onRelation,
          ),
          _tile(
            icon: Icons.badge_rounded,
            title: tr('شناسنامه‌ی من'),
            color: const Color(0xFF6D597A),
            onTap: onCard,
          ),
          _tile(
            icon: Icons.menu_book_rounded,
            title: tr('کتاب شجره'),
            color: const Color(0xFFB07D62),
            onTap: onBook,
          ),
        ],
      ),
    );
  }

  Widget _tile({
    IconData? icon,
    Widget? customIcon,
    required String title,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      elevation: 1.5,
      shadowColor: Colors.black12,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: customIcon ?? Icon(icon, size: 22, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Self-contained vector icon for «نسبت دو نفر» so it always renders crisply
/// on Web CanvasKit without relying on an optional MaterialIcons glyph.
class _HubIconPainter extends CustomPainter {
  final Color color;
  const _HubIconPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = Offset(w * 0.5, h * 0.52);
    final nodes = <Offset>[
      Offset(w * 0.5, h * 0.14),
      Offset(w * 0.85, h * 0.36),
      Offset(w * 0.72, h * 0.84),
      Offset(w * 0.28, h * 0.84),
      Offset(w * 0.15, h * 0.36),
    ];
    final linePaint = Paint()
      ..color = color
      ..strokeWidth = math.max(1.5, w * 0.085)
      ..strokeCap = StrokeCap.round;
    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (final n in nodes) {
      canvas.drawLine(c, n, linePaint);
      canvas.drawCircle(n, w * 0.11, fillPaint);
    }
    canvas.drawCircle(c, w * 0.19, fillPaint);
  }

  @override
  bool shouldRepaint(covariant _HubIconPainter oldDelegate) =>
      oldDelegate.color != color;
}
