import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'chat.dart';
import 'chat_transport.dart';
import 'crypto.dart';
import 'notif.dart';
import 'server_clock.dart';
import 'session.dart';

/// صندوق مدیر — کاملاً روی سرور چت خودمان (کانال `adminbox`)؛
/// بدون ntfy و بدون هیچ واسطهٔ بیرونی.
const String _kAdminChannel = 'adminbox';

/// ارسال پیام به صندوق مدیر. اگر `uid` داده شود، در ابتدای متن پیام
/// برچسب `uid:...` می‌نشیند تا پنل بتواند پاسخ را به همان کاربر برساند.
Future<bool> sendToAdmin(
  String subject,
  String body, {
  String uid = '',
  Map<String, dynamic>? extra,
}) async {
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
    if (extra != null) ...extra,
  });
}

class AdminMessage {
  final String title;
  final String body;
  final String time;

  /// شناسهٔ فرستنده (در صورت وجود) برای رساندن پاسخ به خودِ کاربر
  final String uid;
  final String fromName;
  final String targetId;
  final String targetName;
  final int tsMs;
  final String aurl;
  final bool isReport;
  AdminMessage(
    this.title,
    this.body,
    this.time, [
    this.uid = '',
    this.tsMs = 0,
    this.aurl = '',
    this.fromName = '',
    this.targetId = '',
    this.targetName = '',
    this.isReport = false,
  ]);
}

Future<List<AdminMessage>> fetchAdminMessages() async {
  try {
    final rows = await ChatService.poll(_kAdminChannel, sinceHours: 24 * 90);
    rows.sort((a, b) => ((b['t'] ?? 0) as num).compareTo(((a['t'] ?? 0) as num)));
    final out = <AdminMessage>[];
    for (final m in rows) {
      final text = '${m['x'] ?? m['tx'] ?? ''}';
      if (text.isEmpty && '${m['note'] ?? ''}'.isEmpty) continue;
      var uid = '${m['fid'] ?? ''}'.trim();
      var fromName = '${m['fnm'] ?? ''}'.trim();
      var targetId = '${m['tid'] ?? ''}'.trim();
      var targetName = '${m['tnm'] ?? ''}'.trim();
      var msg = text;

      final um = RegExp(r'^uid:([0-9A-Za-z_-]+)\r?\n').firstMatch(msg);
      if (um != null) {
        if (uid.isEmpty) uid = um.group(1)!;
        msg = msg.substring(um.end);
      }

      // پشتیبانی کامل از گزارش‌های قدیمی (استخراج شناسه و نام پروفایل از متن)
      final subj = '${m['n'] ?? ''}'.trim();
      final isRep = '${m['kind'] ?? ''}' == 'report' ||
          subj.contains('گزارش') ||
          subj.contains('مغایرت') ||
          subj.contains('مشکل') ||
          subj.contains('اصلاح') ||
          msg.contains('شخص مورد نظر:');
      if (targetId.isEmpty) {
        final tm1 = RegExp(r'شناسه:\s*([0-9A-Za-z_-]+)').firstMatch(msg);
        final tm2 = RegExp(r'\(([0-9A-Za-z_-]{4,})\)').firstMatch(subj);
        if (tm1 != null) {
          targetId = tm1.group(1)!;
        } else if (tm2 != null) {
          targetId = tm2.group(1)!;
        }
      }
      if (targetName.isEmpty) {
        final nm1 = RegExp(r'(?:شخص مورد نظر|پروفایل دارای مغایرت):\s*(.+?)\s*(?:—|-|\n|$)')
            .firstMatch(msg);
        if (nm1 != null) targetName = nm1.group(1)!.trim();
      }
      if (fromName.isEmpty) {
        final fn1 = RegExp(r'گزارش‌دهنده:\s*(.+?)\s*(?:\(|$|\n)').firstMatch(msg);
        if (fn1 != null) fromName = fn1.group(1)!.trim();
      }

      final structuredNote = '${m['note'] ?? ''}'.trim();
      final nl = msg.indexOf('\n');
      final firstLine = nl == -1 ? msg.trim() : msg.substring(0, nl).trim();
      final rest = nl == -1 ? '' : msg.substring(nl + 1).trim();
      final useSubj = subj.isNotEmpty && subj != 'پیام به مدیر';
      final title = useSubj ? subj : firstLine;
      var body = structuredNote.isNotEmpty
          ? structuredNote
          : (useSubj ? msg.trim() : rest);
      if (structuredNote.isEmpty && isRep) {
        final marker = RegExp(r'(?:اصلاح مورد نیاز در Family Echo:|توضیحات:)\s*\r?\n?')
            .firstMatch(body);
        if (marker != null) {
          final stripped = body.substring(marker.end).trim();
          if (stripped.isNotEmpty) body = stripped;
        }
      }

      final t = ((m['t'] ?? 0) as num).toInt();
      final ts = DateTime.fromMillisecondsSinceEpoch(t)
          .toString()
          .substring(0, 16)
          .replaceAll('T', ' ');
      out.add(AdminMessage(
        title,
        body,
        ts,
        uid,
        t,
        '${m['aurl'] ?? ''}',
        fromName,
        targetId,
        targetName,
        isRep,
      ));
    }
    return out;
  } catch (_) {
    return [];
  }
}

/// پاسخ مدیر → مستقیماً به گفتگوی خصوصی (DM) بین مدیر و همان کاربر ارسال می‌شود
/// با ارسال صریح `x-admin-token` تا حتی بدون نشست کاربری هم با موفقیت ارسال شود.
Future<({bool ok, String reason})> replyToUserDetailed(
  String uid,
  String userName,
  String text,
) async {
  final cleanUid = uid.trim();
  final cleanText = text.trim();
  if (cleanUid.isEmpty) {
    return (ok: false, reason: 'no_uid');
  }
  if (cleanText.isEmpty) {
    return (ok: false, reason: 'empty_text');
  }
  final now = DateTime.now().millisecondsSinceEpoch;
  final adminId = Session.myId.isNotEmpty
      ? Session.myId
      : (kAdminPersonIds.isNotEmpty ? kAdminPersonIds.first : 'ADMIN');
  final dmCh = dmChannelId(adminId, cleanUid);
  final payload = <String, dynamic>{
    'ty': 'msg',
    'k': 'rep_${now}_$cleanUid',
    'id': 'rep_${now}_$cleanUid',
    'n': 'پاسخ مدیر',
    'x': cleanText,
    'i': adminId,
    't': now,
  };

  // ۱) ارسال مستقیم با x-admin-token روی REST (مطمئن‌ترین مسیر از داخل پنل مدیر)
  try {
    await ChatBackendConfig.load();
    final apiBase = ChatBackendConfig.resolvedApiBase();
    final prefs = await SharedPreferences.getInstance();
    final adminToken = (prefs.getString('admin_email_token') ?? '').trim();
    if (apiBase != null && adminToken.isNotEmpty) {
      final clear = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
      final enc = await encryptBundle(clear, kAppSecret);
      final body = 'BGB1:${base64Encode(enc)}';
      final resp = await http
          .post(
            Uri.parse('$apiBase/channels/${Uri.encodeComponent(dmCh)}/messages'),
            headers: {
              ...Session.authHeaders(jsonContent: true),
              'X-User-Id': adminId,
              'x-admin-token': adminToken,
            },
            body: jsonEncode({
              'id': payload['k'],
              'body': body,
              't': payload['t'] ?? ServerClock.nowMs(),
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        return (ok: true, reason: 'ok');
      }
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        return (ok: false, reason: 'auth_${resp.statusCode}');
      }
    }
  } catch (_) {}

  // ۲) مسیر پشتیبان: WebSocket / REST عادی
  final ok = await ChatService.post(dmCh, payload);
  return (ok: ok, reason: ok ? 'ok' : 'network');
}

Future<bool> replyToUser(String uid, String userName, String text) async {
  final res = await replyToUserDetailed(uid, userName, text);
  return res.ok;
}
