import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_transport.dart';
import 'i18n.dart';
import 'net_client.dart';
import 'session.dart';
import 'sessions.dart';

/// ورود با تلگرام:
/// ۱) برنامه یک token یک‌بارمصرف می‌سازد و شمارهٔ واردشده را نگه می‌دارد.
/// ۲) کاربر به ربات تلگرام می‌رود و شماره را share می‌کند؛ ربات شماره را
///    با deep link برمی‌گرداند (cb=token و phone=شماره).
/// ۳) برنامه token و هر دو شماره را مقایسه می‌کند؛ در صورت تطابق، شماره
///    برای سرور فرستاده می‌شود تا در شجره‌نامه و عضویت طایفه بررسی شود
///    و نشست صادر شود. ربات با سرور ارتباطی ندارد.

/// نام کاربری ربات تلگرام (بدون @)
const String kTelegramBotUsername = 'Shajera_bot';

/// مسیر لینک بازگشت روی دامنهٔ برنامه (deep link عمومی برای وب و اندروید)
const String kTelegramAuthPath = '/tg-auth';

/// عمر نشست ورود در انتظار: ده دقیقه (هم‌زمان با ربات)
const Duration kTelegramPendingTtl = Duration(minutes: 10);

const String _kPendingToken = 'tg_pending_token';
const String _kPendingPhone = 'tg_pending_phone';
const String _kPendingTs = 'tg_pending_ts';

/// وقتی صفحهٔ ورود تلگرام باز است، لینک‌های بازگشتی فقط همان‌جا پردازش
/// می‌شوند تا گیت و صفحه هم‌زمان سر یک token رقابت نکنند.
bool tgLoginScreenActive = false;

// ===== نرمال‌سازی شماره موبایل =====

/// ارقام فارسی (۰-۹) و عربی (٠-٩) به لاتین تبدیل و بقیهٔ نویسه‌ها حذف می‌شوند.
String digitsToAscii(String s) {
  final b = StringBuffer();
  for (final unit in s.codeUnits) {
    if (unit >= 0x30 && unit <= 0x39) {
      b.writeCharCode(unit);
    } else if (unit >= 0x6F0 && unit <= 0x6F9) {
      b.writeCharCode(0x30 + unit - 0x6F0);
    } else if (unit >= 0x660 && unit <= 0x669) {
      b.writeCharCode(0x30 + unit - 0x660);
    }
  }
  return b.toString();
}

/// شماره به قالب ملی ایران (09xxxxxxxxx) تبدیل می‌شود:
/// +98 / 0098 / 98 و ارقام فارسی یا عربی پشتیبانی می‌شوند.
String normalizePhoneNational(String raw) {
  var d = digitsToAscii(raw);
  if (d.startsWith('0098')) {
    d = '0${d.substring(4)}';
  } else if (d.startsWith('98') && d.length == 12) {
    d = '0${d.substring(2)}';
  }
  if (d.length == 10 && d.startsWith('9')) d = '0$d';
  return d;
}

bool isValidPhoneNational(String normalized) =>
    RegExp(r'^09\d{9}$').hasMatch(normalized);

// ===== token یک‌بارمصرف و نشست در انتظار =====

String newTelegramToken() {
  final rnd = Random.secure();
  final hex = List<int>.generate(12, (_) => rnd.nextInt(256))
      .map((e) => e.toRadixString(16).padLeft(2, '0'))
      .join();
  return 'tg_cb_$hex';
}

String telegramBotStartUrl(String token) =>
    'https://t.me/$kTelegramBotUsername?start=${Uri.encodeComponent(token)}';

class TgPendingLogin {
  final String token;
  final String phone;
  final int tsMs;
  const TgPendingLogin({
    required this.token,
    required this.phone,
    required this.tsMs,
  });

  bool get isFresh =>
      DateTime.now().millisecondsSinceEpoch - tsMs <
      kTelegramPendingTtl.inMilliseconds;
}

Future<void> saveTgPending({
  required String token,
  required String phoneNational,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_kPendingToken, token);
  await prefs.setString(_kPendingPhone, phoneNational);
  await prefs.setInt(
      _kPendingTs, DateTime.now().millisecondsSinceEpoch);
}

Future<TgPendingLogin?> loadTgPending() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final token = (prefs.getString(_kPendingToken) ?? '').trim();
    final phone = (prefs.getString(_kPendingPhone) ?? '').trim();
    final ts = prefs.getInt(_kPendingTs) ?? 0;
    if (token.isEmpty || phone.isEmpty || ts == 0) return null;
    final pending = TgPendingLogin(token: token, phone: phone, tsMs: ts);
    if (!pending.isFresh) {
      await clearTgPending();
      return null;
    }
    return pending;
  } catch (_) {
    return null;
  }
}

Future<void> clearTgPending() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kPendingToken);
    await prefs.remove(_kPendingPhone);
    await prefs.remove(_kPendingTs);
  } catch (_) {}
}

/// تطابق کامل لینک بازگشتی با نشست در انتظار: token و هر دو شماره.
bool tgReturnMatches(TgPendingLogin pending, String cb, String returnedPhone) =>
    pending.token == cb &&
    normalizePhoneNational(returnedPhone) == pending.phone;

// ===== درخواست نشست از سرور =====

enum TgLoginOutcomeType {
  success,
  mismatch,
  notFound,
  notInClan,
  expired,
  blocked,
  rateLimited,
  offline,
}

class TgLoginOutcome {
  final TgLoginOutcomeType type;
  final String personId;
  final String token;
  const TgLoginOutcome(this.type, {this.personId = '', this.token = ''});
}

String tgOutcomeMessage(TgLoginOutcome o) {
  switch (o.type) {
    case TgLoginOutcomeType.success:
      return tr('خوش آمدید! ورود با موفقیت انجام شد ✓');
    case TgLoginOutcomeType.mismatch:
      return tr('شماره‌ها مطابقت ندارند — دوباره تلاش کنید');
    case TgLoginOutcomeType.notFound:
      return tr('شماره‌ی شما در شجره‌نامه ثبت نشده — با مدیر تماس بگیرید');
    case TgLoginOutcomeType.notInClan:
      return tr(
          'این برنامه‌ی خصوصی است و فقط برای طایفه‌ی میرمحمد خان مجاز است — افراد غیرمجوز ورود و دسترسی ندارند');
    case TgLoginOutcomeType.expired:
      return tr('نشست ورود منقضی شده است. دوباره تلاش کنید.');
    case TgLoginOutcomeType.blocked:
      return tr('ورود برای این حساب مجاز نیست. با مدیر تماس بگیرید.');
    case TgLoginOutcomeType.rateLimited:
      return tr('تعداد تلاش‌ها بیش از حد مجاز است. چند دقیقهٔ دیگر تلاش کنید.');
    case TgLoginOutcomeType.offline:
      return tr('خطا در ارتباط با سرور. اتصال اینترنت را بررسی کنید.');
  }
}

Future<TgLoginOutcome> verifyTelegramPhoneOnServer(
    String phoneNational) async {
  try {
    final api = ChatBackendConfig.resolvedApiBase();
    if (api == null) return const TgLoginOutcome(TgLoginOutcomeType.offline);
    final deviceId = await Sessions.deviceId();
    final deviceLabel = Sessions.deviceLabel();
    final resp = await Net.client
        .post(
          Uri.parse('$api/auth/telegram/verify'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'phone': phoneNational,
            'device_id': deviceId,
            'device_label': deviceLabel,
          }),
        )
        .timeout(const Duration(seconds: 10));
    Map<String, dynamic> j = const {};
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic>) j = decoded;
    } catch (_) {}
    if (resp.statusCode == 200) {
      final matched = j['matched'] == true;
      final inClan = j['in_clan'] == true;
      final token = '${j['token'] ?? ''}';
      final pid = '${j['person_id'] ?? ''}';
      if (matched && inClan && token.isNotEmpty && pid.isNotEmpty) {
        return TgLoginOutcome(TgLoginOutcomeType.success,
            personId: pid, token: token);
      }
      if (matched && !inClan) {
        return const TgLoginOutcome(TgLoginOutcomeType.notInClan);
      }
      if (!matched) return const TgLoginOutcome(TgLoginOutcomeType.notFound);
      return const TgLoginOutcome(TgLoginOutcomeType.offline);
    }
    if (resp.statusCode == 403) {
      return const TgLoginOutcome(TgLoginOutcomeType.blocked);
    }
    if (resp.statusCode == 429) {
      return const TgLoginOutcome(TgLoginOutcomeType.rateLimited);
    }
    return const TgLoginOutcome(TgLoginOutcomeType.offline);
  } catch (_) {
    return const TgLoginOutcome(TgLoginOutcomeType.offline);
  }
}

/// برقراری نشست پس از ورود موفق با تلگرام (همان الگوی ورود با کد دعوت).
Future<void> establishTelegramSession(String personId, String token) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('unlocked', true);
  await prefs.setString('my_id', personId);
  await prefs.setString('entry_method', tr('تلگرام'));
  await Session.setAuthToken(token);
  await Session.load();
}

// ===== دریافت لینک بازگشتی =====

/// آیا این Uri لینک بازگشتی ربات است (پارامترهای cb و phone دارد)؟
bool isTelegramReturnUri(Uri uri) =>
    (uri.queryParameters['cb'] ?? '').isNotEmpty &&
    (uri.queryParameters['phone'] ?? '').isNotEmpty;

/// پردازش لینک بازگشتی ربات؛ اگر پارامترهای لازم نباشند null برمی‌گردد.
/// token در هر نتیجه (موفق یا ناموفق) پاک می‌شود — یک‌بارمصرف است.
Future<TgLoginOutcome?> handleTelegramReturnUri(Uri uri) async {
  final cb = (uri.queryParameters['cb'] ?? '').trim();
  final phone = (uri.queryParameters['phone'] ?? '').trim();
  if (cb.isEmpty || phone.isEmpty) return null;

  final pending = await loadTgPending();
  if (pending == null) {
    return const TgLoginOutcome(TgLoginOutcomeType.expired);
  }
  final ok = tgReturnMatches(pending, cb, phone);
  await clearTgPending();
  if (!ok) return const TgLoginOutcome(TgLoginOutcomeType.mismatch);

  final res = await verifyTelegramPhoneOnServer(pending.phone);
  if (res.type == TgLoginOutcomeType.success) {
    await establishTelegramSession(res.personId, res.token);
  }
  return res;
}

/// جریان لینک‌های ورودی برنامه (فقط پلتفرم‌های نیتیو؛ وب جدا مدیریت می‌شود).
Stream<Uri>? telegramReturnStream() {
  if (kIsWeb) return null;
  return AppLinks().uriLinkStream.where(isTelegramReturnUri);
}

/// لینک اولیه هنگام شروع سرد برنامه (فقط نیتیو).
Future<Uri?> telegramInitialUri() async {
  if (kIsWeb) return null;
  try {
    return await AppLinks().getInitialLink();
  } catch (_) {
    return null;
  }
}
