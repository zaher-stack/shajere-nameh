import 'data.dart';
import 'notify_admin.dart';
import 'session.dart';

/// ارسال گزارش اصلاح مشخصات یک فرد به صندوق مدیر (جدا از فایل حجیم پنل مدیریت
/// تا `person_screen.dart` در باندل اولیه باعث بارگذاری `admin_panel_screen.dart` نشود).
Future<bool> reportPersonProblem(Person p, String note) async {
  return sendToAdmin(
    'گزارش مشکل: ${p.displayName} (${p.id})',
    'شخص مورد نظر: ${p.displayName} — شناسه: ${p.id}\n'
        'اصلاح مورد نیاز در Family Echo:\n$note',
    uid: Session.myId,
  );
}
