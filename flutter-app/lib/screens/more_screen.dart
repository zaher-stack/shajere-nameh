import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../main.dart';
import '../theme.dart';
import '../updater.dart';
import 'card_screen.dart';
import 'book_screen.dart';
import 'branches_screen.dart';
import 'events_screen.dart';
import 'relation_screen.dart';
import 'person_screen.dart';
import 'profile_screen.dart';
import 'admin_panel_screen.dart';
import '../session.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: Brand.gradient,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 44, 16, 20),
          child: const Text('⚙️ بیشتر',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.bold)),
        ),
        const SizedBox(height: 8),
        _item(context, Icons.admin_panel_settings_rounded, 'پنل مدیریت',
            const Color(0xFFE76F51),
            () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const AdminPanelScreen()))),
        _item(context, Icons.manage_accounts_rounded, 'تکمیل پروفایل و گزارش‌ها',
            const Color(0xFF457B9D),
            () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const ProfileScreen()))),
        _item(context, Icons.badge_rounded, 'شناسنامه‌ی خانوادگی من',
            const Color(0xFF6D597A), () async {
          final prefs = await SharedPreferences.getInstance();
          final id = prefs.getString('my_id') ?? '';
          if (!context.mounted) return;
          if (id.isNotEmpty) {
            Navigator.push(context,
                MaterialPageRoute(builder: (_) => CardScreen(personId: id)));
          }
        }),
        _item(context, Icons.account_tree_rounded, 'شاخه‌های طایفه',
            const Color(0xFF2A9D8F),
            () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const BranchesScreen()))),
        _item(context, Icons.link_rounded, 'محاسبه‌ی نسبت دو نفر',
            const Color(0xFFE76F51),
            () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const RelationScreen()))),
        _item(context, Icons.menu_book_rounded, 'نمای کتاب شجره‌نامه',
            const Color(0xFFB07D62),
            () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const BookScreen()))),
        _item(context, Icons.event_rounded, 'برنامه‌ها و گردهمایی‌ها',
            Brand.teal,
            () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const EventsScreen()))),
        _item(context, Icons.system_update_rounded, 'به‌روزرسانی برنامه',
            const Color(0xFF457B9D), () async {
          await Updater.checkAll();
          if (!context.mounted) return;
          final state = Updater.checkState.value;
          final url = Updater.updateDownloadUrl.value;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(state == 'error'
                  ? 'بررسی ممکن نشد — اتصال اینترنت را بررسی کنید.'
                  : url != null
                      ? 'نسخه‌ی جدید موجود است — از نشان نسخه بالای صفحه‌ی خانه به‌روزرسانی کنید.'
                      : 'شما از آخرین نسخه استفاده می‌کنید ✓')));
        }),
        _item(context, Icons.info_rounded, 'درباره برنامه و حریم خصوصی',
            Brand.navy, () {
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('درباره برنامه'),
              content: const Text(
                'شجره‌نامه‌ی بگ‌زاده‌های بانه — طایفه‌ی میر محمد خان\n\n'
                'این برنامه کاملاً آفلاین است و اطلاعات داخل خود برنامه '
                'نگهداری می‌شود.\n\n'
                'به‌روزرسانی داده‌ها به‌صورت خودکار و بی‌سروصدا انجام می‌شود.\n\n'
                'حریم خصوصی خانواده را رعایت کنید؛ اطلاعات تماس را در اختیار '
                'افراد غیر عضو قرار ندهید.',
                style: TextStyle(height: 1.9),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('بستن')),
              ],
            ),
          );
        }),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.logout_rounded, color: Colors.red),
            ),
            title: const Text('خروج از حساب',
                style:
                    TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
            subtitle: const Text('بعد از خروج، برای ورود دوباره کد دعوت لازم است',
                style: TextStyle(fontSize: 11)),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('خروج از حساب'),
                  content: const Text('از حساب خود خارج می‌شوید؟'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('انصراف')),
                    ElevatedButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('خروج')),
                  ],
                ),
              );
              if (ok == true) {
                final prefs = await SharedPreferences.getInstance();
                await prefs.remove('unlocked');
                await prefs.remove('my_id');
                Session.reset();
                if (!context.mounted) return;
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const SplashGate()),
                  (route) => false,
                );
              }
            },
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            'نسخه‌ی $kAppVersion · ${data.persons.length} نفر در شجره',
            style: const TextStyle(color: Brand.textMuted, fontSize: 11),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _item(BuildContext context, IconData icon, String title, Color color,
      VoidCallback onTap) {
    return Card(
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: color.withOpacity(0.13),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        title: Text(title,
            style:
                const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
        trailing: const Icon(Icons.chevron_left_rounded,
            color: Brand.textMuted),
        onTap: onTap,
      ),
    );
  }
}
