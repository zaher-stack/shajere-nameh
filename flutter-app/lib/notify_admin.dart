import 'dart:convert';
import 'dart:io';
import 'app_secret.dart';

Future<bool> sendToAdmin(String subject, String body) async {
  try {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    final req = await client.postUrl(Uri.parse('https://ntfy.sh/$kNtfyTopic'));
    req.headers.set('Title', '=?UTF-8?B?${base64Encode(utf8.encode(subject))}?=');
    req.headers.set('Tags', 'bell');
    req.write('$subject\n$body');
    final resp = await req.close().timeout(const Duration(seconds: 15));
    await resp.drain().catchError((_) {});
    client.close();
    return resp.statusCode == 200;
  } catch (_) {
    return false;
  }
}

class AdminMessage {
  final String title;
  final String body;
  final String time;
  AdminMessage(this.title, this.body, this.time);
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
          final msg = (j['message'] ?? '') as String;
          final title = (j['title'] ?? '') as String;
          final ts = DateTime.fromMillisecondsSinceEpoch(
                  ((j['time'] ?? 0) as num).toInt() * 1000)
              .toString()
              .substring(0, 16)
              .replaceAll('T', ' ');
          out.add(AdminMessage(title, msg, ts));
        }
      } catch (_) {}
    }
    return out;
  } catch (_) {
    return [];
  }
}

Future<bool> replyToUser(String userName, String text) async {
  return sendToAdmin('پاسخ مدیر به $userName', text);
}
