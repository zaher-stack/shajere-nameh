import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_transport.dart';
import 'i18n.dart';
import 'tg_ls_signal_stub.dart'
    if (dart.library.js_interop) 'tg_ls_signal_web.dart' as tg_ls;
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

/// لاگ اشکال‌زدایی جریان ورود تلگرام (فقط با تعریف TG_DEBUG در زمان ساخت؛
/// در نسخهٔ انتشار پیش‌فرض خاموش است).
const bool _tgDebugLog =
    bool.fromEnvironment('TG_DEBUG', defaultValue: false);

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

/// شمارهٔ بین‌المللی بدون «+» از پیش‌شماره و شمارهٔ ملی ساخته می‌شود:
/// ایران: 98 + ده رقم با شروع 9 — عراق: 964 + ده رقم با شروع 7.
/// اگر پیش‌شماره خالی باشد از روی خود شماره حدس زده می‌شود (صفر ابتدایی،
/// بدون صفر، یا شکل بین‌المللی کامل با +98/0098/98 و +964/00964/964).
/// ارقام فارسی و عربی هم پشتیبانی می‌شوند. نامعتبر یعنی null.
String? canonicalPhoneIntl({
  String ccDigits = '',
  required String nationalDigits,
}) {
  var cc = digitsToAscii(ccDigits);
  if (cc.startsWith('00')) cc = cc.substring(2);
  var nat = digitsToAscii(nationalDigits);
  if (cc == '98' || cc == '964') {
    if (nat.startsWith('0')) nat = nat.substring(1);
    final okStart = cc == '98' ? nat.startsWith('9') : nat.startsWith('7');
    return (nat.length == 10 && okStart) ? '$cc$nat' : null;
  }
  if (cc.isNotEmpty) {
    // پیش‌شمارهٔ دستیِ دیگر: بدون صفر ابتدایی به شماره چسبانده می‌شود.
    if (nat.startsWith('0')) nat = nat.substring(1);
    if (nat.length >= 7 && cc.length + nat.length <= 15) return '$cc$nat';
    return null;
  }
  if (nat.startsWith('00964')) {
    final r = nat.substring(5);
    return (r.length == 10 && r.startsWith('7')) ? '964$r' : null;
  }
  if (nat.startsWith('0098')) {
    final r = nat.substring(4);
    return (r.length == 10 && r.startsWith('9')) ? '98$r' : null;
  }
  if (nat.length == 13 && nat.startsWith('964') && nat[3] == '7') return nat;
  if (nat.length == 12 && nat.startsWith('98') && nat[2] == '9') return nat;
  if (nat.length == 11 && nat.startsWith('09')) {
    return '98${nat.substring(1)}';
  }
  if (nat.length == 11 && nat.startsWith('07')) {
    return '964${nat.substring(1)}';
  }
  if (nat.length == 10 && nat.startsWith('9')) return '98$nat';
  if (nat.length == 10 && nat.startsWith('7')) return '964$nat';
  return null;
}

/// هر شمارهٔ خام (بازگشتی از ربات یا ذخیره‌شده در شجره‌نامه)
/// به فرم بین‌المللی کانونی تبدیل می‌شود؛ نامعتبر یعنی null.
String? canonicalPhoneFromRaw(String raw) =>
    canonicalPhoneIntl(nationalDigits: raw);

/// ورودیِ فقط‌ارقام لاتین: ارقام فارسی/عربی به لاتین تبدیل و بقیه حذف می‌شوند.
class LatinDigitsInputFormatter extends TextInputFormatter {
  const LatinDigitsInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final converted = digitsToAscii(newValue.text);
    return TextEditingValue(
      text: converted,
      selection: TextSelection.collapsed(offset: converted.length),
    );
  }
}

// ===== token یک‌بارمصرف و نشست در انتظار =====

String newTelegramToken() {
  final rnd = Random.secure();
  final hex = List<int>.generate(12, (_) => rnd.nextInt(256))
      .map((e) => e.toRadixString(16).padLeft(2, '0'))
      .join();
  // پیشوند token مبدأ درخواست را مشخص می‌کند تا ربات لینک بازگشت را
  // دقیقاً به همان‌جا برگرداند: برنامهٔ نیتیو tg_cb_ و وب/PWA ‏tg_wb_.
  return kIsWeb ? 'tg_wb_$hex' : 'tg_cb_$hex';
}

/// آیا این token از جریان وب (مرورگر یا PWA نصب‌شده) آمده است؟
bool telegramTokenIsWeb(String token) => token.startsWith('tg_wb_');

String telegramBotStartUrl(String token) =>
    'https://t.me/$kTelegramBotUsername?start=${Uri.encodeComponent(token)}';

/// لینک ربات برای «درخواست ثبت شماره» (وقتی شماره در شجره‌نامه نیست)؛
/// شماره به شکل بین‌المللیِ بدون + در پارامتر start می‌رود.
String telegramAdminContactUrl(String canonicalIntl) =>
    'https://t.me/$kTelegramBotUsername?start=${Uri.encodeComponent('tg_reg_$canonicalIntl')}';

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
  required String phone,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_kPendingToken, token);
  await prefs.setString(_kPendingPhone, phone);
  await prefs.setInt(
      _kPendingTs, DateTime.now().millisecondsSinceEpoch);
  if (_tgDebugLog) debugPrint('[TG] pending saved token=$token phone=$phone');
}

Future<TgPendingLogin?> loadTgPending() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final token = (prefs.getString(_kPendingToken) ?? '').trim();
    final phone = (prefs.getString(_kPendingPhone) ?? '').trim();
    final ts = prefs.getInt(_kPendingTs) ?? 0;
    if (token.isEmpty || phone.isEmpty || ts == 0) return null;
    // نشست‌های ذخیره‌شده با قالب قدیمی (09…) هم به فرم کانونی تبدیل می‌شوند.
    final canonical = canonicalPhoneFromRaw(phone) ?? phone;
    final pending = TgPendingLogin(token: token, phone: canonical, tsMs: ts);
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
    canonicalPhoneFromRaw(returnedPhone) == pending.phone;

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
  final String deviceCredential;
  const TgLoginOutcome(this.type,
      {this.personId = '', this.token = '', this.deviceCredential = ''});
}

String tgOutcomeMessage(TgLoginOutcome o) {
  switch (o.type) {
    case TgLoginOutcomeType.success:
      return tr('خوش آمدید! ورود با موفقیت انجام شد ✓');
    case TgLoginOutcomeType.mismatch:
      return tr('شماره‌ها مطابقت ندارند — دوباره تلاش کنید');
    case TgLoginOutcomeType.notFound:
      return tr('شما جزو طایفهٔ میرمحمد خان نیستید و حق ورود ندارید. اگر از اعضای این طایفه هستید و شماره‌تان ثبت نشده است، با مدیر تماس بگیرید.');
    case TgLoginOutcomeType.notInClan:
      return tr(
          'شما جزو طایفهٔ میرمحمد خان نیستید و حق ورود به این برنامه را ندارید. این برنامه خصوصی است و فقط اعضای این طایفه مجاز به ورود هستند.');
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

Future<TgLoginOutcome> verifyTelegramPhoneOnServer(String phoneIntl) async {
  try {
    final api = ChatBackendConfig.resolvedApiBase();
    if (api == null) return const TgLoginOutcome(TgLoginOutcomeType.offline);
    final deviceId = await Sessions.deviceId();
    final deviceLabel = Sessions.deviceLabel();
    final ident = await Sessions.deviceIdentity();
    final resp = await Net.client
        .post(
          Uri.parse('$api/auth/telegram/verify'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'phone': phoneIntl,
            'device_id': deviceId,
            'device_label': deviceLabel,
            'device_model': ident['model'] ?? '',
            'device_serial': ident['serial'] ?? '',
            'device_key': ident['key'] ?? '',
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
      final cred = '${j['device_credential'] ?? ''}';
      if (matched && inClan && token.isNotEmpty && pid.isNotEmpty) {
        return TgLoginOutcome(TgLoginOutcomeType.success,
            personId: pid, token: token, deviceCredential: cred);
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
Future<void> establishTelegramSession(String personId, String token,
    {String deviceCredential = '', String phoneIntl = ''}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('unlocked', true);
  await prefs.setString('my_id', personId);
  final emBase = tr('تلگرام');
  var emText = emBase;
  final ph = phoneIntl.trim();
  if (ph.isNotEmpty) {
    var localPh = ph;
    if (localPh.startsWith('98') && localPh.length >= 12) {
      localPh = '0${localPh.substring(2)}';
    }
    emText = '$emBase · ${localizeDigits(localPh)}';
  }
  await prefs.setString('entry_method', emText);
  await Session.setAuthToken(token);
  if (deviceCredential.isNotEmpty) {
    await Session.setDeviceCredential(deviceCredential);
  }
  await Session.load();
}

// ===== دریافت لینک بازگشتی =====

/// سیگنال بین‌تبی تکمیل ورود تلگرام در وب (localStorage)؛ در نیتیو بی‌اثر.
String? tgReadLoginDone() => tg_ls.tgReadLoginDone();
void tgClearLoginDone() => tg_ls.tgClearLoginDone();
void tgSignalLoginDone(String token) => tg_ls.tgSignalLoginDone(token);

/// پرس‌وجو از سرور: آیا ربات برای این نشست (cb) شماره ثبت کرده است؟
/// بازگشت خودکار به مبدأ: اپ در حالت انتظار این را دوره‌ای می‌پرسد و
/// به‌محض ثبت شماره روی سرور، ورود را خودش کامل می‌کند (بدون دکمهٔ ادامه).
Future<String?> fetchTelegramLinkedPhone(String cb) async {
  try {
    final api = ChatBackendConfig.resolvedApiBase();
    if (api == null) return null;
    final resp = await Net.client
        .get(Uri.parse(
            '$api/auth/telegram/link?cb=${Uri.encodeQueryComponent(cb)}'))
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return null;
    final decoded = jsonDecode(resp.body);
    if (decoded is Map<String, dynamic>) {
      final ph = '${decoded['phone'] ?? ''}'.trim();
      if (ph.isNotEmpty) return ph;
    }
    return null;
  } catch (_) {
    return null;
  }
}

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
  final String verifyPhone;
  final String signalToken;
  if (pending == null) {
    // بازگشت پاسخ ربات به مبدأ درخواست: اگر نشست در انتظار (مثلاً به‌دلیل
    // کشته‌شدن پروسس برنامه هنگام باز بودن تلگرام) در دسترس نباشد، شمارهٔ
    // داخل لینک برگشتی همان شماره‌ای است که کاربر در ربات به اشتراک گذاشته
    // و لینک فقط پس از آن اشتراک ساخته می‌شود؛ با همان شماره روی سرور
    // بررسی می‌شود تا ورود از هر مبدأیی کامل شود.
    final canon = canonicalPhoneFromRaw(phone);
    if (canon == null ||
        !(cb.startsWith('tg_cb_') || cb.startsWith('tg_wb_'))) {
      return const TgLoginOutcome(TgLoginOutcomeType.expired);
    }
    verifyPhone = canon;
    signalToken = cb;
  } else {
    final ok = tgReturnMatches(pending, cb, phone);
    await clearTgPending();
    if (!ok) return const TgLoginOutcome(TgLoginOutcomeType.mismatch);
    verifyPhone = pending.phone;
    signalToken = pending.token;
  }

  final res = await verifyTelegramPhoneOnServer(verifyPhone);
  if (_tgDebugLog) {
    debugPrint('[TG] return outcome=${res.type} pid=${res.personId}'
        ' cred=${res.deviceCredential.isNotEmpty}');
  }
  if (res.type == TgLoginOutcomeType.success) {
    await establishTelegramSession(res.personId, res.token,
        deviceCredential: res.deviceCredential, phoneIntl: verifyPhone);
    // در وب، لینک بازگشتی ممکن است در تب دیگری (Custom Tab) باز شده باشد؛
    // با این سیگنال، تب مبدأ (در حالت انتظار) متوجه می‌شود و خودش وارد
    // برنامه می‌شود. در نیتیو این فراخوانی بی‌اثر است.
    tg_ls.tgSignalLoginDone(signalToken);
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
