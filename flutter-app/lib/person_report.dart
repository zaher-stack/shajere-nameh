import 'data.dart';
import 'i18n.dart';
import 'notify_admin.dart';
import 'session.dart';

/// ارسال گزارش اصلاح مشخصات یک فرد به صندوق مدیر (جدا از فایل حجیم پنل مدیریت
/// تا `person_screen.dart` در باندل اولیه باعث بارگذاری `admin_panel_screen.dart` نشود).
Future<bool> reportPersonProblem(Person p, String note) async {
  final reporterId = Session.myId;
  final reporterName = reporterId.isNotEmpty
      ? (AppData.instance.byId(reporterId)?.displayName ?? reporterId)
      : tr('کاربر');
  final cleanNote = note.trim();
  return sendToAdmin(
    trf('گزارش مغایرت: {0}', [p.displayName]),
    'گزارش‌دهنده: $reporterName ($reporterId)\n'
        'پروفایل دارای مغایرت: ${p.displayName} — شناسه: ${p.id}\n'
        'توضیحات:\n$cleanNote',
    uid: reporterId,
    extra: {
      'kind': 'report',
      'tid': p.id,
      'tnm': p.displayName,
      'fid': reporterId,
      'fnm': reporterName,
      'note': cleanNote,
    },
  );
}
