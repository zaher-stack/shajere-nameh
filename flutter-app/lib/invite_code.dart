import 'dart:convert';
import 'dart:math';
import 'i18n.dart';
import 'package:cryptography/cryptography.dart';
import 'net_client.dart';
import 'app_secret.dart';
import 'chat_transport.dart';
import 'data.dart';
import 'session.dart';
import 'sessions.dart';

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
    final resp = await Net.client.get(Uri.parse('$api/health'))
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

String _nonce4() {
  final r = Random.secure();
  var out = '';
  for (var i = 0; i < 4; i++) {
    out += _b32[r.nextInt(_b32.length)];
  }
  return out;
}

Future<String> makeInviteCode(String personId, String creatorId,
    {DateTime? validUntil}) async {
  final creator = creatorId.isEmpty ? 'ADMIN' : creatorId;
  // قاعدهٔ فوت‌شده: برای شخص فوت‌شده کد دعوت ساخته نمی‌شود (مرجع نهایی سرور است).
  if (AppData.instance.byId(personId)?.deceased == true) return '';
  final until = validUntil ??
      DateTime.now().toUtc().add(Duration(days: inviteValidDays));
  final days = until.millisecondsSinceEpoch ~/ 86400000;
  final expiresMs = until.millisecondsSinceEpoch;
  var code = '';
  // هر صدور نانس تازه دارد تا کد قبلیِ مصرف‌شده/ابطال‌شده/منقضی دوباره
  // ساخته نشود. اگر سرور همین کد را پایانی اعلام کند، با نانس جدید تکرار می‌شود.
  for (var attempt = 0; attempt < 4; attempt++) {
    final nonce = _nonce4();
    final suffix = await _mac('invite:$personId.$creator.$days.$nonce');
    code = '$personId-$creator-${_b32Int(days)}-$nonce-$suffix';
    final res = await registerInviteOnServer(
      code: code,
      personId: personId,
      creatorId: creator,
      expiresMs: expiresMs,
    );
    if (res.ok) return res.code.isNotEmpty ? res.code : code;
    if (res.error != 'already_used' &&
        res.error != 'revoked' &&
        res.error != 'expired') {
      return code;
    }
  }
  return code;
}

/// ثبت کد دعوت در سرور تا یک‌بارمصرف و قابل ابطال از پنل مدیریت باشد.
class _InviteIssueResult {
  final bool ok;
  final String code;
  final String error;
  const _InviteIssueResult({required this.ok, this.code = '', this.error = ''});
}

Future<_InviteIssueResult> registerInviteOnServer({
  required String code,
  required String personId,
  required String creatorId,
  required int expiresMs,
}) async {
  try {
    final api = ChatBackendConfig.resolvedApiBase();
    if (api == null) return const _InviteIssueResult(ok: false, error: 'offline');
    final resp = await Net.client.post(
          Uri.parse('$api/invites/issue'),
          headers: Session.authHeaders(jsonContent: true),
          body: jsonEncode({
            'code': code,
            'person_id': personId,
            'creator_id': creatorId,
            'expires_ms': expiresMs,
          }),
        )
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      var issued = code;
      try {
        final j = jsonDecode(resp.body);
        if (j is Map && j['code'] != null) issued = '${j['code']}';
      } catch (_) {}
      return _InviteIssueResult(ok: true, code: issued);
    }
    var err = '';
    try {
      final j = jsonDecode(resp.body);
      if (j is Map) err = '${j['error'] ?? ''}';
    } catch (_) {}
    return _InviteIssueResult(ok: false, error: err);
  } catch (_) {
    return const _InviteIssueResult(ok: false, error: 'offline');
  }
}

class InviteRedeemResult {
  final bool ok;
  final String token;
  final String error; // '' | not_found | revoked | already_used | expired | rate_limited | offline
  const InviteRedeemResult({required this.ok, this.token = '', this.error = ''});
}

/// مصرف اتمیک کد دعوت روی سرور و دریافت توکن نشست امضاشده.
Future<InviteRedeemResult> redeemInviteOnServer(
  String code, {
  String deviceId = '',
  String deviceLabel = '',
}) async {
  try {
    final api = ChatBackendConfig.resolvedApiBase();
    if (api == null) return const InviteRedeemResult(ok: false, error: 'offline');
    final ident = await Sessions.deviceIdentity();
    final resp = await Net.client.post(
          Uri.parse('$api/invites/redeem'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'code': code.trim().toUpperCase(),
            'device_id': deviceId,
            'device_label': deviceLabel,
            'device_model': ident['model'] ?? '',
            'device_serial': ident['serial'] ?? '',
            'device_key': ident['key'] ?? '',
          }),
        )
        .timeout(const Duration(seconds: 8));
    final j = jsonDecode(resp.body) as Map<String, dynamic>;
    if (resp.statusCode == 200 && j['ok'] == true) {
      return InviteRedeemResult(ok: true, token: '${j['token'] ?? ''}');
    }
    return InviteRedeemResult(ok: false, error: '${j['error'] ?? 'unknown'}');
  } catch (_) {
    return const InviteRedeemResult(ok: false, error: 'offline');
  }
}

/// صدور توکن نشست سرور برای ورودهای احرازشدهٔ غیر از کد دعوت (هویت پله‌به‌پله).
Future<String?> issueServerSession(
  String uid, {
  String entryMethod = 'verified_identity',
  String deviceId = '',
  String deviceLabel = '',
}) async {
  try {
    final api = ChatBackendConfig.resolvedApiBase();
    if (api == null || uid.isEmpty) return null;
    // ورود قدم‌به‌قدم/ویزارد هرگز برای پروفایل فوت‌شده نشست نمی‌خواهد (سرور هم رد می‌کند).
    if (AppData.instance.byId(uid)?.deceased == true) return null;
    final ident = await Sessions.deviceIdentity();
    final resp = await Net.client.post(
          Uri.parse('$api/auth/session'),
          headers: {
            'Content-Type': 'application/json',
            if (Session.authToken.isNotEmpty)
              'X-Session-Token': Session.authToken,
          },
          body: jsonEncode({
            'user_id': uid,
            'entry_method': entryMethod,
            'device_id': deviceId,
            'device_label': deviceLabel,
            'device_model': ident['model'] ?? '',
            'device_serial': ident['serial'] ?? '',
            'device_key': ident['key'] ?? '',
            if (Session.deviceCredential.isNotEmpty)
              'device_credential': Session.deviceCredential,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final tok = '${j['token'] ?? ''}';
      if (tok.isNotEmpty) {
        await Session.setAuthToken(tok);
        final dc = '${j['device_credential'] ?? ''}'.trim();
        if (dc.isNotEmpty) await Session.setDeviceCredential(dc);
        return tok;
      }
    }
  } catch (_) {}
  return null;
}

/// ابطال توکن نشست سرور هنگام خروج از حساب.
Future<void> revokeServerSession() async {
  try {
    final tok = Session.authToken;
    final api = ChatBackendConfig.resolvedApiBase();
    if (api != null && tok.isNotEmpty) {
      await Net.client.post(
            Uri.parse('$api/auth/logout'),
            headers: Session.authHeaders(jsonContent: true),
            body: jsonEncode({
              if (Session.deviceCredential.isNotEmpty)
                'device_credential': Session.deviceCredential,
            }),
          )
          .timeout(const Duration(seconds: 5));
    }
    await Session.setDeviceCredential('');
  } catch (_) {}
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
  // قالب جدید یکتا: شناسه-سازنده-تاریخ-نانس-امضا
  // (هر صدور کد تازه می‌سازد؛ کد مصرف‌شده دوباره صادر نمی‌شود)
  if (parts.length == 5) {
    final pid = parts[0];
    final creator = parts[1];
    final days = _b32Decode(parts[2]);
    if (days == null) return null;
    if (AppData.instance.byId(pid) == null) return null;
    final suffix = await _mac('invite:$pid.$creator.$days.${parts[3]}');
    if (parts[4] != suffix) return null;
    final today = await _serverTodayDays();
    if (today > days) {
      return ParsedCode(pid, creator, expired: true);
    }
    if (days > today + inviteValidDays) {
      return ParsedCode(pid, creator, expired: true);
    }
    return ParsedCode(pid, creator);
  }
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
  return tr('🎁 شما به شبکه‌ی خانواده‌ی بگ‌زاده‌های بانه دعوت شدید!\n\n') +
      trf('کد دعوت شما: {0}\n\n', [code]) +
      tr('در برنامه، این کد را وارد کنید تا مستقیم وارد شوید.\n') +
      trf('(دعوت‌نامه‌ی {0}{1})\n', [
        name,
        creatorName.isNotEmpty
            ? trf(' — از طرف {0}', [creatorName])
            : ''
      ]) +
      trf('این کد فقط تا {0} روز (تا انتهای فردا) معتبر است.',
          [localizeDigits('$inviteValidDays')]);
}
