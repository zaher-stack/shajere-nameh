import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'app_secret.dart';
import 'data.dart';

const _b32 = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

Future<String> makeInviteCode(String personId) async {
  final mac = await Hmac.sha256().calculateMac(
    utf8.encode('invite:' + personId),
    secretKey: SecretKey(utf8.encode(kAppSecret)),
  );
  var suffix = '';
  for (var i = 0; i < 6; i++) {
    suffix += _b32[mac.bytes[i] % _b32.length];
  }
  return '$personId-$suffix';
}

Future<bool> validateInviteCode(String code) async {
  final parts = code.trim().toUpperCase().split('-');
  if (parts.length != 2) return false;
  final pid = parts[0];
  final suffix = parts[1];
  final p = AppData.instance.byId(pid);
  if (p == null) return false;
  final expected = await makeInviteCode(pid);
  return expected == '$pid-$suffix';
}

Future<String?> personIdFromCode(String code) async {
  final ok = await validateInviteCode(code);
  if (!ok) return null;
  return code.trim().toUpperCase().split('-')[0];
}

String inviteMessage(String name, String code) {
  return '🎁 شما به شبکه‌ی خانواده‌ی بگ‌زاده‌های بانه دعوت شدید!\n\n'
      'کد دعوت شما: $code\n\n'
      'در برنامه، این کد را وارد کنید و به سؤالات هویتی پاسخ دهید.\n'
      '(دعوت‌نامه‌ی $name)';
}
