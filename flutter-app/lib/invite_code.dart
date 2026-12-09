import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'app_secret.dart';
import 'data.dart';

const _b32 = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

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

Future<String> makeInviteCode(String personId, String creatorId) async {
  final creator = creatorId.isEmpty ? 'ADMIN' : creatorId;
  final suffix = await _mac('invite:$personId.$creator');
  return '$personId-$creator-$suffix';
}

class ParsedCode {
  final String targetId;
  final String creatorId;
  ParsedCode(this.targetId, this.creatorId);
}

Future<ParsedCode?> parseInviteCode(String code) async {
  final raw = code.trim().toUpperCase();
  final parts = raw.split('-');
  if (parts.length == 2) {
    final pid = parts[0];
    if (AppData.instance.byId(pid) == null) return null;
    final suffix = await _mac('invite:$pid.ADMIN');
    final legacy = await _mac('invite:$pid');
    if (parts[1] == suffix || parts[1] == legacy) {
      return ParsedCode(pid, '');
    }
    return null;
  }
  if (parts.length == 3) {
    final pid = parts[0];
    final creator = parts[1];
    if (AppData.instance.byId(pid) == null) return null;
    final suffix = await _mac('invite:$pid.$creator');
    if (parts[2] == suffix) {
      return ParsedCode(pid, creator);
    }
    return null;
  }
  return null;
}

String inviteMessage(String name, String code, String creatorName) {
  return '🎁 شما به شبکه‌ی خانواده‌ی بگ‌زاده‌های بانه دعوت شدید!\n\n'
      'کد دعوت شما: $code\n\n'
      'در برنامه، این کد را وارد کنید تا مستقیم وارد شوید.\n'
      '(دعوت‌نامه‌ی $name${creatorName.isNotEmpty ? ' — از طرف $creatorName' : ''})';
}
