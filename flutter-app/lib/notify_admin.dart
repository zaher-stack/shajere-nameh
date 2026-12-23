import 'chat.dart';

/// صندوق مدیر — کاملاً روی سرور چت خودمان (کانال `adminbox`)؛
/// بدون ntfy و بدون هیچ واسطهٔ بیرونی.
const String _kAdminChannel = 'adminbox';

/// ارسال پیام به صندوق مدیر. اگر `uid` داده شود، در ابتدای متن پیام
/// برچسب `uid:...` می‌نشیند تا پنل بتواند پاسخ را به همان کاربر برساند.
Future<bool> sendToAdmin(String subject, String body,
    {String uid = ''}) async {
  final payload = uid.isEmpty ? body : 'uid:$uid\n$body';
  final now = DateTime.now().millisecondsSinceEpoch;
  final key = 'adm_${now}_${payload.hashCode}';
  return ChatService.postOrQueue(_kAdminChannel, {
    'ty': 'msg',
    'k': key,
    'id': key,
    'n': subject,
    'x': payload,
    'i': 'adm',
    't': now,
  });
}

class AdminMessage {
  final String title;
  final String body;
  final String time;

  /// شناسهٔ فرستنده (در صورت وجود) برای رساندن پاسخ به خودِ کاربر
  final String uid;
  final int tsMs;
  final String aurl;
  AdminMessage(this.title, this.body, this.time,
      [this.uid = '', this.tsMs = 0, this.aurl = '']);
}

Future<List<AdminMessage>> fetchAdminMessages() async {
  try {
    final rows = await ChatService.poll(_kAdminChannel, sinceHours: 24 * 14);
    rows.sort((a, b) => ((b['t'] ?? 0) as num).compareTo(((a['t'] ?? 0) as num)));
    final out = <AdminMessage>[];
    for (final m in rows) {
      final text = '${m['x'] ?? m['tx'] ?? ''}';
      if (text.isEmpty) continue;
      var uid = '';
      var msg = text;
      final um = RegExp(r'^uid:([0-9A-Za-z]+)\n').firstMatch(msg);
      if (um != null) {
        uid = um.group(1)!;
        msg = msg.substring(um.end);
      }
      final nl = msg.indexOf('\n');
      final title = nl == -1 ? msg.trim() : msg.substring(0, nl).trim();
      final body = nl == -1 ? '' : msg.substring(nl + 1);
      final t = ((m['t'] ?? 0) as num).toInt();
      final ts = DateTime.fromMillisecondsSinceEpoch(t)
          .toString()
          .substring(0, 16)
          .replaceAll('T', ' ');
      out.add(AdminMessage(title, body, ts, uid, t,
            '${m['aurl'] ?? ''}'));
    }
    return out;
  } catch (_) {
    return [];
  }
}

/// پاسخ مدیر → به چت عمومیِ خودِ کاربر فرستاده می‌شود (با برچسب `to`
/// تا فقط خودِ او ببیند و به او اعلان داده شود).
Future<bool> replyToUser(String uid, String userName, String text) async {
  if (uid.isEmpty || text.trim().isEmpty) return false;
  final now = DateTime.now().millisecondsSinceEpoch;
  return ChatService.post('public', {
    'ty': 'msg',
    'id': 'rep_${now}_$uid',
    'to': uid,
    'n': 'پاسخ مدیر',
    'x': text.trim(),
    'i': 'admin',
    't': now,
  });
}
