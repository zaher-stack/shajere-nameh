import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'app_secret.dart';
import 'chat_transport.dart';
import 'data.dart';

const _b32 = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// مدت اعتبار کد دعوت (روز)
const int inviteValidDays = 1;

/// عدد فارسی برای نمایش متن‌های اعتبار کد
String faDigits(int n) => n
    .toString()
    .replaceAll('0', '۰')
    .replaceAll('1', '۱')
    .replaceAll('2', '۲')
    .replaceAll('3', '۳')
    .replaceAll('4', '۴')
    .replaceAll('5', '۵')
    .replaceAll('6', '۶')
    .replaceAll('7', '۷')
    .replaceAll('8', '۸')
    .replaceAll('9', '۹');

/// رشتهٔ عددی به الفبای بی‌سی‌۳۲ (بدون حروف مبهم)
String _b32Int(int n) {
  if (n <= 0) return 'A';
  var s = '';
  var v = n;
  while (v > 0) {
    s = _b32[v % 32] + s;
    v ~/= 32;
  }
  return s;
}

int? _b32Decode(String s) {
  if (s.isEmpty) return null;
  var n = 0;
  for (final ch in s.split('')) {
    final i = _b32.indexOf(ch);
    if (i < 0) return null;
    n = n * 32 + i;
  }
  return n;
}

int _todayDays() =>
    DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000;

/// روز جاری از ساعتِ سرور خودمان تا اختلاف ساعت دستگاه کاربر
/// (مثلاً کامپیوتر با تاریخ اشتباه) باعث رد شدن کد معتبر نشود.
Future<int> _serverTodayDays() async {
  try {
    final api = ChatBackendConfig.resolvedApiBase();
    if (api == null) return _todayDays();
    final resp = await http
        .get(Uri.parse('$api/health'))
        .timeout(const Duration(seconds: 4));
    if (resp.statusCode == 200) {
      final j = jsonDecode(resp.body);
      if (j is Map && j['now'] is num) {
        return DateTime.fromMillisecondsSinceEpoch((j['now'] as num).toInt())
            .toUtc()
            .millisecondsSinceEpoch ~/
            86400000;
      }
    }
  } catch (_) {}
  return _todayDays();
}

Future<String> _mac(String payload) async {
  final mac = await Hmac.sha256().calculateMac(
    utf8.encode(payload),
    secretKey: SecretKey(utf8.encode(kAppSecret)),
  );
  var suffix = '';
  for (var i = 0; i < 6; i++) {
    suffix += _b32[mac.bytes[i] % _b32.length];
  }
  return suffix;
}

Future<String> makeInviteCode(String personId, String creatorId,
    {DateTime? validUntil}) async {
  final creator = creatorId.isEmpty ? 'ADMIN' : creatorId;
  final until = validUntil ??
      DateTime.now().toUtc().add(Duration(days: inviteValidDays));
  final days = until.millisecondsSinceEpoch ~/ 86400000;
  final suffix = await _mac('invite:$personId.$creator.$days');
  return '$personId-$creator-${_b32Int(days)}-$suffix';
}

class ParsedCode {
  final String targetId;
  final String creatorId;

  /// کد سالم است ولی مهلت آن گذشته
  final bool expired;
  ParsedCode(this.targetId, this.creatorId, {this.expired = false});
}

/// P2: محدودیت تلاش برای کد دعوت (جلوگیری از brute-force)
const int kInviteMaxAttempts = 3;

Future<ParsedCode?> parseInviteCode(String code) async {
  final raw = code.trim().toUpperCase();
  final parts = raw.split('-');
  // قالب جدید: شناسه-سازنده-تاریخ-امضا (انقضا لازم است)
  if (parts.length == 4) {
    final pid = parts[0];
    final creator = parts[1];
    final days = _b32Decode(parts[2]);
    if (days == null) return null;
    if (AppData.instance.byId(pid) == null) return null;
    final suffix = await _mac('invite:$pid.$creator.$days');
    if (parts[3] != suffix) return null;
    final today = await _serverTodayDays();
    if (today > days) {
      return ParsedCode(pid, creator, expired: true);
    }
    // کدهای قدیمی با اعتبار بیشتر از حد مجاز ( inviteValidDays ) پذیرفته نمی‌شوند
    if (days > today + inviteValidDays) {
      return ParsedCode(pid, creator, expired: true);
    }
    return ParsedCode(pid, creator);
  }
  // قالب‌های قدیمی (بدون انقضا) دیگر پذیرفته نمی‌شوند
  return null;
}

String inviteMessage(String name, String code, String creatorName) {
  return '🎁 شما به شبکه‌ی خانواده‌ی بگ‌زاده‌های بانه دعوت شدید!\n\n'
      'کد دعوت شما: $code\n\n'
      'در برنامه، این کد را وارد کنید تا مستقیم وارد شوید.\n'
      '(دعوت‌نامه‌ی $name${creatorName.isNotEmpty ? ' — از طرف $creatorName' : ''})\n'
      'این کد فقط تا ${faDigits(inviteValidDays)} روز (تا انتهای فردا) معتبر است.';
}
