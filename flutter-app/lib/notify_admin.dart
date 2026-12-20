import 'dart:convert';
import 'dart:io';
import 'app_secret.dart';
import 'chat.dart';

/// ارسال پیام به صندوق مدیر. اگر `uid` داده شود، در ابتدای متن پیام
/// برچسب `uid:...` می‌نشیند تا پنل بتواند پاسخ را به همان کاربر برساند.
Future<bool> sendToAdmin(String subject, String body,
    {String uid = ''}) async {
  final payload = uid.isEmpty ? body : 'uid:$uid\n$body';
  // تلاش اول و دوم: POST (روش اصلی)
  for (var attempt = 1; attempt <= 2; attempt++) {
    try {
      final client =
          HttpClient()..connectionTimeout = const Duration(seconds: 12);
      final req = await client.postUrl(Uri.parse('https://ntfy.sh/$kNtfyTopic'));
      req.headers
          .set('Title', '=?UTF-8?B?${base64Encode(utf8.encode(subject))}?=');
      req.headers.set('Tags', 'bell');
      req.write('$subject\n$payload');
      final resp = await req.close().timeout(const Duration(seconds: 15));
      await resp.drain().catchError((_) {});
      client.close();
      // ignore: avoid_print
      print('[NTFY] POST attempt=$attempt status=${resp.statusCode}');
      if (resp.statusCode == 200) return true;
    } catch (e) {
      // ignore: avoid_print
      print('[NTFY] POST attempt=$attempt error=$e');
    }
    await Future.delayed(const Duration(seconds: 2));
  }
  // تلاش سوم: GET publish (مسیری که روی مرورگر گوشی جواب می‌دهد)
  try {
    final client =
        HttpClient()..connectionTimeout = const Duration(seconds: 12);
    final q = Uri.encodeComponent(subject);
    final m = Uri.encodeComponent('$subject\n$payload');
    final req = await client
        .getUrl(Uri.parse('https://ntfy.sh/$kNtfyTopic/publish?title=$q&message=$m'));
    final resp = await req.close().timeout(const Duration(seconds: 15));
    await resp.drain().catchError((_) {});
    client.close();
    // ignore: avoid_print
    print('[NTFY] GET status=${resp.statusCode}');
    return resp.statusCode == 200;
  } catch (e) {
    // ignore: avoid_print
    print('[NTFY] GET error=$e');
    return false;
  }
}

class AdminMessage {
  final String title;
  final String body;
  final String time;

  /// شناسهٔ فرستنده (در صورت وجود) برای رساندن پاسخ به خودِ کاربر
  final String uid;
  AdminMessage(this.title, this.body, this.time, [this.uid = '']);
}

Future<List<AdminMessage>> fetchAdminMessages() async {
  try {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    final req = await client.getUrl(
        Uri.parse('https://ntfy.sh/$kNtfyTopic/json?poll=1'));
    final resp = await req.close().timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      client.close();
      return [];
    }
    final body = await resp.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
    client.close();
    final out = <AdminMessage>[];
    for (final line in body.split('\n')) {
      if (line.trim().isEmpty) continue;
      try {
        final j = jsonDecode(line) as Map<String, dynamic>;
        if (j['event'] == 'message') {
          var msg = (j['message'] ?? '') as String;
          var uid = '';
          final um = RegExp(r'^uid:([0-9A-Za-z]+)\n').firstMatch(msg);
          if (um != null) {
            uid = um.group(1)!;
            msg = msg.substring(um.end);
          }
          final title = (j['title'] ?? '') as String;
          final ts = DateTime.fromMillisecondsSinceEpoch(
                  ((j['time'] ?? 0) as num).toInt() * 1000)
              .toString()
              .substring(0, 16)
              .replaceAll('T', ' ');
          out.add(AdminMessage(title, msg, ts, uid));
        }
      } catch (_) {}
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
