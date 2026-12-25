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
          _tile(Icons.search_rounded, 'جستجوی خانواده', const Color(0xFF2A9D8F),
              familySearchAction(onSelectTab)),
          _tile(Icons.hub_rounded, 'نسبت دو نفر', const Color(0xFFE76F51), onRelation),
          _tile(Icons.badge_rounded, 'شناسنامه‌ی من', const Color(0xFF6D597A), onCard),
          _tile(Icons.menu_book_rounded, 'کتاب شجره', const Color(0xFFB07D62), onBook),
        ],
      ),
    );
  }

  Widget _tile(IconData icon, String title, Color color, VoidCallback onTap) {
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
                child: Icon(icon, size: 22, color: color),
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
