import 'package:flutter/material.dart';
import '../view_scope.dart';
import '../deferred_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../channels.dart';
import '../main.dart';
import '../theme.dart';
import '../updater.dart';
import 'card_screen.dart' deferred as card_screen;
import 'book_screen.dart' deferred as book_screen;
import 'branches_screen.dart' deferred as branches_screen;
import 'events_screen.dart' deferred as events_screen;
import 'relation_screen.dart';
import 'person_screen.dart';
import 'profile_screen.dart' deferred as profile_screen;
import 'council_screen.dart' deferred as council_screen;
import 'security_screens.dart' deferred as security_screens;
import 'funds_screen.dart' deferred as funds_screen;
import 'invite_picker_screen.dart' deferred as invite_picker_screen;
import 'admin_panel_screen.dart' deferred as admin_panel;
import '../invite_code.dart';
import '../session.dart';
import '../funds.dart';
import '../changelog.dart' deferred as changelog;
import '../tree_chart_screen.dart' deferred as tree_chart_screen;
import '../tree_store.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Updater.dataVersionNotifier,
      builder: (context, _, __) {
        final data = AppData.instance;
        final topPad = MediaQuery.of(context).padding.top;
        return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: Brand.gradient,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(16, topPad > 0 ? topPad + 14 : 20, 16, 20),
          child: const Text('⚙️ بیشتر',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.bold)),
        ),
        const SizedBox(height: 8),
        _sectionTitle('پروفایل و تنظیمات'),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            gradient: Brand.gradient,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              UpdatePill(onTap: () => checkAppUpdatesNow(context)),
              const SizedBox(width: 8),
              SiteSyncPill(onTap: () => syncSiteNow(context)),
            ],
          ),
        ),
        _item(
            context,
            Icons.manage_accounts_rounded,
            'تکمیل پروفایل و گزارش‌ها',
            const Color(0xFF457B9D),
            () => openView(context, DeferredPage(load: () => profile_screen.loadLibrary(), builder: (_) => profile_screen.ProfileScreen(), label: 'در حال بارگذاری پروفایل…'))),
        _item(
            context,
            Icons.notifications_active_rounded,
            'صدا و نوتیفیکیشن',
            const Color(0xFFE76F51),
            () => openView(context, DeferredPage(load: () => security_screens.loadLibrary(), builder: (_) => security_screens.NotifSettingsScreen(), label: 'در حال بارگذاری تنظیمات نوتیفیکیشن…'))),
        _item(
            context,
            Icons.phonelink_lock_rounded,
            'نشست‌های فعال (امنیت)',
            const Color(0xFF6D597A),
            () => openView(context, DeferredPage(load: () => security_screens.loadLibrary(), builder: (_) => security_screens.SessionsScreen(), label: 'در حال بارگذاری نشست‌های فعال…'))),
        if (!const bool.fromEnvironment('BAZAAR'))
          _item(context, Icons.system_update_rounded, 'به‌روزرسانی برنامه',
              const Color(0xFF457B9D), () => checkAppUpdatesNow(context)),
        _sectionTitle('خانواده و شجره'),
        _item(context, Icons.badge_rounded, 'شناسنامه‌ی خانوادگی من',
            const Color(0xFF6D597A), () async {
          final prefs = await SharedPreferences.getInstance();
          final id = prefs.getString('my_id') ?? '';
          if (!context.mounted) return;
          if (id.isNotEmpty) {
            openView(
                  context,
                  DeferredPage(load: () => card_screen.loadLibrary(), builder: (_) => card_screen.CardScreen(personId: id), label: 'در حال بارگذاری شناسنامه…'));
          }
        }),
        _item(
            context,
            Icons.account_tree_rounded,
            'چارت شجره‌نامه',
            const Color(0xFF2A9D8F),
            () => openView(
                  context,
                  DeferredPage(load: () => tree_chart_screen.loadLibrary(), builder: (_) => tree_chart_screen.TreeChartScreen(), label: 'در حال بارگذاری چارت شجره‌نامه…'),
                )),
        _item(
            context,
            Icons.account_tree_rounded,
            'شاخه‌های طایفه',
            const Color(0xFF2A9D8F),
            () => openView(context, DeferredPage(load: () => branches_screen.loadLibrary(), builder: (_) => branches_screen.BranchesScreen(), label: 'در حال بارگذاری شاخه‌ها…'))),
        _item(context, Icons.menu_book_rounded, 'کتاب شجره',
            const Color(0xFF6D597A),
            () => openView(context, DeferredPage(load: () => book_screen.loadLibrary(), builder: (_) => book_screen.BookScreen(), label: 'در حال بارگذاری کتاب شجره…'))),
        _sectionTitle('شورا و امور طایفه'),
        if (ChannelRegistry.isCouncilMember(Session.myId, Session.isAdmin))
          _item(
              context,
              Icons.account_balance_rounded,
              'داشبورد شورا',
              const Color(0xFF457B9D),
              () => openView(context, DeferredPage(load: () => council_screen.loadLibrary(), builder: (_) => council_screen.CouncilScreen(), label: 'در حال بارگذاری داشبورد شورا…'))),
        _item(
            context,
            Icons.payments_rounded,
            'صندوق‌های مالی',
            const Color(0xFF2A9D8F),
            () => openView(context, DeferredPage(load: () => funds_screen.loadLibrary(), builder: (_) => funds_screen.FundsScreen(), label: 'در حال بارگذاری صندوق‌ها…')),
            badge: FundRegistry.hasDueFor(Session.myId)),
        _item(context, Icons.event_rounded, 'برنامه‌ها و گردهمایی‌ها',
            Brand.teal, () => openView(context, DeferredPage(load: () => events_screen.loadLibrary(), builder: (_) => events_screen.EventsScreen(), label: 'در حال بارگذاری برنامه‌ها…'))),
        _item(
            context,
            Icons.card_giftcard_rounded,
            'دعوت عضو جدید',
            const Color(0xFFE76F51),
            () => openView(context, DeferredPage(load: () => invite_picker_screen.loadLibrary(), builder: (_) => invite_picker_screen.InvitePickerScreen(), label: 'در حال بارگذاری دعوت عضو…'))),
        if (Session.isAdmin) _sectionTitle('مدیریت سیستم'),
        if (Session.isAdmin)
          _item(
              context,
              Icons.admin_panel_settings_rounded,
              'پنل مدیریت',
              const Color(0xFFE76F51),
              () => openView(
                    context,
                    DeferredPage(
                      load: () => admin_panel.loadLibrary(),
                      builder: (_) => admin_panel.AdminPanelScreen(),
                      label: 'در حال بارگذاری پنل مدیریت…',
                      fullScreen: true,
                    ),
                  )),
        _sectionTitle('درباره و پشتیبانی'),
        _item(
            context,
            Icons.history_rounded,
            'تغییرات نسخه',
            const Color(0xFF457B9D),
            () => openView(
                  context,
                  DeferredPage(load: () => changelog.loadLibrary(), builder: (_) => changelog.ChangelogScreen(), label: 'در حال بارگذاری تغییرات نسخه…'),
                )),
        _item(context, Icons.info_rounded, 'درباره برنامه و راهنما', Brand.navy,
            () => showAboutSheet(context)),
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
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
            subtitle: const Text(
                'بعد از خروج، برای ورود دوباره کد دعوت لازم است',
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
                try {
                  await TreeStore.save();
                } catch (_) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(
                        'ذخیرهٔ پیشرفت شجره‌نامه انجام نشد؛ خروج را دوباره تلاش کنید.'),
                  ));
                  return;
                }
                await revokeServerSession();
                final prefs = await SharedPreferences.getInstance();
                await prefs.remove('unlocked');
                await prefs.remove('my_id');
                await prefs.remove('user_session_token');
                await Session.clearWebBackup();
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
            'نسخه‌ی ${Updater.currentAppVersion} · ${data.persons.length} نفر در شجره',
            style: const TextStyle(color: Brand.textMuted, fontSize: 11),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
      },
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 2),
      child: Text(title,
          style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Brand.navy)),
    );
  }

  Widget _item(BuildContext context, IconData icon, String title, Color color,
      VoidCallback onTap,
      {bool badge = false}) {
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
        title: Row(
          children: [
            Flexible(
              child: Text(title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13.5)),
            ),
            if (badge) ...[
              const SizedBox(width: 7),
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                    color: Color(0xFFE53935), shape: BoxShape.circle),
              ),
            ],
          ],
        ),
        trailing:
            const Icon(Icons.chevron_left_rounded, color: Brand.textMuted),
        onTap: onTap,
      ),
    );
  }
}

void showAboutSheet(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('درباره‌ی برنامه'),
      content: const SingleChildScrollView(
        child: Text(
          'شجره‌نامه‌ی بگ‌زاده‌های بانه — شبکه‌ی خصوصی طایفه‌ی میر محمد خان\n\n'
          'این برنامه برای اعضای نسل میر محمد خان ساخته شده تا خانواده‌ی '
          'بزرگ خود را بهتر بشناسند.\n\n'
          '🔹 جستجوی خانواده: نام هر عضوی را پیدا کنید\n'
          '🔹 نسبت دو نفر: بدانید هر کسی چه نسبتی با شما دارد و نقطه‌ی '
          'اشتراک شما کیست\n'
          '🔹 شجره‌ی کامل: نردبان نیاکان تا میر محمد خان و کتاب شاخه‌ها\n'
          '🔹 شناسنامه‌ی خانوادگی: سند رسمی خانوادگی شما\n'
          '🔹 گفتگوی خانواده: گفتگوی طایفه و شاخه‌ی خودتان\n'
          '🔹 برنامه‌ها: گردهمایی‌ها و اطلاعیه‌های طایفه\n'
          '🔹 دعوت: برای بستگان کد دعوت بسازید\n\n'
          'اطلاعات شجره داخل برنامه نگهداری می‌شود و به‌روزرسانی آن '
          'خودکار است. گفتگو و برنامه‌ها برای دریافت پیام به اینترنت '
          'نیاز دارند.\n\n'
          '🔒 حریم خصوصی: نام و جزئیات بانوان فقط برای بستگان درجه ۱ تا ۴ '
          'نمایش داده می‌شود و اطلاعات تماس محرمانه است.',
          style: TextStyle(height: 1.9, fontSize: 12.5),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('بستن')),
      ],
    ),
  );
}
