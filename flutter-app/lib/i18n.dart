import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n_strings.dart';
import 'jalali.dart';

/// سوئیچ اضطراری خاموش‌کردن دوزبانگی:
///
/// اگر روزی تصمیم به بازگشت گرفته شد، با `true` کردن همین یک ثابت و انتشار
/// دوباره (بدون هیچ تغییر دیگری) کل برنامه به فارسیِ قبلی برمی‌گردد.
/// بازگشتِ بدون کد جدید در `ROLLBACK-BILINGUAL.md` (ریشهٔ مخزن) آمده است.
const bool kI18nDisabled = false;

enum AppLang { fa, ckb }

enum AppCalendar { jalali, gregorian }

class LocalePrefs {
  final AppLang lang;
  final AppCalendar calendar;
  final bool calendarExplicit;

  const LocalePrefs({
    this.lang = AppLang.fa,
    this.calendar = AppCalendar.jalali,
    this.calendarExplicit = false,
  });

  LocalePrefs copyWith({
    AppLang? lang,
    AppCalendar? calendar,
    bool? calendarExplicit,
  }) =>
      LocalePrefs(
        lang: lang ?? this.lang,
        calendar: calendar ?? this.calendar,
        calendarExplicit: calendarExplicit ?? this.calendarExplicit,
      );
}

/// تنظیمات سراسری زبان/تقویم. پیش‌فرض: فارسی + شمسی (رفتار فعلی برنامه).
final ValueNotifier<LocalePrefs> localePrefs =
    ValueNotifier<LocalePrefs>(const LocalePrefs());

AppLang get currentLang =>
    kI18nDisabled ? AppLang.fa : localePrefs.value.lang;

AppCalendar get currentCalendar =>
    kI18nDisabled ? AppCalendar.jalali : localePrefs.value.calendar;

Future<bool> loadLocalePrefs() async {
  if (kI18nDisabled) return false;
  try {
    final prefs = await SharedPreferences.getInstance();
    final lang =
        prefs.getString('i18n_lang') == 'ckb' ? AppLang.ckb : AppLang.fa;
    final explicit = prefs.getBool('i18n_calendar_explicit') ?? false;
    final calStr = prefs.getString('i18n_calendar');
    AppCalendar cal;
    if (calStr == 'gregorian') {
      cal = AppCalendar.gregorian;
    } else if (calStr == 'jalali') {
      cal = AppCalendar.jalali;
    } else {
      cal = lang == AppLang.ckb
          ? AppCalendar.gregorian
          : AppCalendar.jalali;
    }
    localePrefs.value = LocalePrefs(
      lang: lang,
      calendar: cal,
      calendarExplicit: explicit,
    );
    return prefs.containsKey('i18n_lang');
  } catch (_) {
    // هرگز مانع استارت نشو؛ پیش‌فرض فارسی/شمسی می‌ماند.
    return false;
  }
}

Future<void> _persistLocalePrefs() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'i18n_lang', localePrefs.value.lang == AppLang.ckb ? 'ckb' : 'fa');
    await prefs.setString(
        'i18n_calendar',
        localePrefs.value.calendar == AppCalendar.gregorian
            ? 'gregorian'
            : 'jalali');
    await prefs.setBool(
        'i18n_calendar_explicit', localePrefs.value.calendarExplicit);
  } catch (_) {}
}

Future<void> setAppLang(AppLang lang) async {
  final cur = localePrefs.value;
  var cal = cur.calendar;
  if (!cur.calendarExplicit) {
    cal = lang == AppLang.ckb ? AppCalendar.gregorian : AppCalendar.jalali;
  }
  localePrefs.value = cur.copyWith(lang: lang, calendar: cal);
  await _persistLocalePrefs();
  try {
    langChangeHook?.call();
  } catch (_) {}
}

/// هوک اختیاری (توسط main ست می‌شود) برای همگام‌سازی زبان با سرور اعلان‌ها
void Function()? langChangeHook;

Future<void> setAppCalendar(AppCalendar cal) async {
  localePrefs.value =
      localePrefs.value.copyWith(calendar: cal, calendarExplicit: true);
  await _persistLocalePrefs();
}

/// ترجمهٔ رشتهٔ ثابت فارسی. اگر ترجمهٔ سۆرانی نباشد، خودِ فارسی برمی‌گردد.
String tr(String fa) {
  if (kI18nDisabled || localePrefs.value.lang == AppLang.fa) return fa;
  return kCkbStrings[fa] ?? fa;
}

/// ترجمهٔ قالب جای‌دار؛ `{0}`، `{1}`… با آرگومان‌ها پر می‌شوند.
String trf(String templateFa, [List<Object?> args = const []]) {
  var tpl = templateFa;
  if (!kI18nDisabled && localePrefs.value.lang == AppLang.ckb) {
    tpl = kCkbStrings[templateFa] ?? templateFa;
  }
  var out = tpl;
  for (var i = 0; i < args.length; i++) {
    out = out.replaceAll('{$i}', '${args[i] ?? ''}');
  }
  return out;
}

/// ترجمه با زبان مشخص؛ برای حالتی که زبان نمایش داده از زبان رابط کاربری
/// جداست (مثلاً نتایج جستجو به زبان تایپ کاربر).
String trIn(AppLang lang, String fa) {
  if (kI18nDisabled || lang == AppLang.fa) return fa;
  return kCkbStrings[fa] ?? fa;
}

String trfIn(AppLang lang, String templateFa,
    [List<Object?> args = const []]) {
  var out = trIn(lang, templateFa);
  for (var i = 0; i < args.length; i++) {
    out = out.replaceAll('{$i}', '${args[i] ?? ''}');
  }
  return out;
}

// ---------------------------------------------------------------------------
// ارقام و نام‌های ماه
// ---------------------------------------------------------------------------

const List<String> _faDigitChars = [
  '۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'
];
const List<String> _ckbDigitChars = [
  '٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'
];

String _digitsFor(String s, AppLang lang) {
  final table = lang == AppLang.ckb ? _ckbDigitChars : _faDigitChars;
  final buf = StringBuffer();
  for (final ch in s.split('')) {
    final code = ch.codeUnitAt(0);
    if (code >= 0x30 && code <= 0x39) {
      buf.write(table[code - 0x30]);
    } else {
      buf.write(ch);
    }
  }
  return buf.toString();
}

String localizeDigits(String s) => _digitsFor(s, currentLang);

const List<String> kMonthsCkbJalali = [
  'خاکەلێوە',
  'بانەمەڕ',
  'جۆزەردان',
  'پووشپەڕ',
  'گەلاوێژ',
  'خەرمانان',
  'ڕەزبەر',
  'گەڵاڕێزان',
  'سەرماوەز',
  'بەفرەباران',
  'ڕێبەندان',
  'ڕەشەمە',
];

const List<String> kMonthsFaGregorian = [
  'ژانویه',
  'فوریه',
  'مارس',
  'آوریل',
  'مه',
  'ژوئن',
  'ژوئیه',
  'اوت',
  'سپتامبر',
  'اکتبر',
  'نوامبر',
  'دسامبر',
];

const List<String> kMonthsCkbGregorian = [
  'کانوونی دووەم',
  'شوبات',
  'ئازار',
  'نیسان',
  'ئایار',
  'حوزەیران',
  'تەممووز',
  'ئاب',
  'ئەیلوول',
  'تشرینی یەکەم',
  'تشرینی دووەم',
  'کانوونی یەکەم',
];

List<String> _monthNames(AppCalendar cal, AppLang lang) {
  if (cal == AppCalendar.jalali) {
    return lang == AppLang.ckb ? kMonthsCkbJalali : Jalali.monthNames;
  }
  return lang == AppLang.ckb ? kMonthsCkbGregorian : kMonthsFaGregorian;
}

List<String> monthNamesFor(AppCalendar cal, AppLang lang) =>
    _monthNames(cal, lang);

/// نام کوتاه روزهای هفته، از شنبه (هم‌تراز Jalali.weekDay).
List<String> weekdayShortNames(AppLang lang) =>
    lang == AppLang.ckb
        ? const ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ھ']
        : Jalali.weekNames;

// ---------------------------------------------------------------------------
// قالب‌بندی مرکزی تاریخ (تنها مسیر مجاز نمایش تاریخ در برنامه)
// ---------------------------------------------------------------------------

String _prettyDate(AppCalendar cal, AppLang lang, int y, int m, int d) {
  final month = _monthNames(cal, lang)[m - 1];
  final day = _digitsFor('$d', lang);
  final year = _digitsFor('$y', lang);
  return lang == AppLang.ckb ? '$dayی $month $year' : '$day $month $year';
}

String formatAppDate(DateTime dt, {bool numeric = false}) {
  final cal = currentCalendar;
  final lang = currentLang;
  if (cal == AppCalendar.jalali) {
    final j = Jalali.fromGregorian(dt.year, dt.month, dt.day);
    if (numeric) return _digitsFor('${j.jy}/${j.jm}/${j.jd}', lang);
    return _prettyDate(cal, lang, j.jy, j.jm, j.jd);
  }
  if (numeric) return _digitsFor('${dt.year}/${dt.month}/${dt.day}', lang);
  return _prettyDate(cal, lang, dt.year, dt.month, dt.day);
}

String formatAppDateTime(DateTime dt) {
  final hm =
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  return '${formatAppDate(dt, numeric: true)} ${_digitsFor(hm, currentLang)}';
}

/// برچسب دورهٔ صندوق. کلید داخلی دوره میلادی `yyyy-mm` است
/// (FundRegistry.periodOf)؛ نمایش بر اساس تقویم انتخابی کاربر تبدیل می‌شود.
String formatAppPeriod(String periodKey) {
  final parts = periodKey.split('-');
  if (parts.length != 2) return periodKey;
  final gy = int.tryParse(parts[0]) ?? 0;
  final gm = int.tryParse(parts[1]) ?? 0;
  if (gy == 0 || gm < 1 || gm > 12) return periodKey;
  final cal = currentCalendar;
  final lang = currentLang;
  if (cal == AppCalendar.gregorian) {
    final month = _monthNames(cal, lang)[gm - 1];
    final year = _digitsFor('$gy', lang);
    return lang == AppLang.ckb ? '$monthی $year' : '$month $year';
  }
  final j = Jalali.fromGregorian(gy, gm, 15);
  final month = _monthNames(cal, lang)[j.jm - 1];
  final year = _digitsFor('${j.jy}', lang);
  return lang == AppLang.ckb ? '$monthی $year' : '$month $year';
}

/// ماه/روز عددی در تقویم انتخابی کاربر — مثال: «۹/۳۰» یا «12/21».
String formatAppMonthDay(DateTime dt) {
  if (currentCalendar == AppCalendar.jalali) {
    final j = Jalali.fromGregorian(dt.year, dt.month, dt.day);
    return _digitsFor('${j.jm}/${j.jd}', currentLang);
  }
  return _digitsFor('${dt.month}/${dt.day}', currentLang);
}

// ---------------------------------------------------------------------------
// تبدیل تاریخ داخل متن آزاد (مثل متن اعلان مدیر)
// فقط الگوهای شناخته‌شده و معتبر تبدیل می‌شوند؛ مورد مبهم دست‌نخورده می‌ماند.
// ---------------------------------------------------------------------------

class _MonthSpec {
  final int month;
  final AppCalendar cal;
  const _MonthSpec(this.month, this.cal);
}

final Map<String, _MonthSpec> _monthLookup = _buildMonthLookup();

Map<String, _MonthSpec> _buildMonthLookup() {
  final map = <String, _MonthSpec>{};
  for (var i = 0; i < 12; i++) {
    map[Jalali.monthNames[i]] = _MonthSpec(i + 1, AppCalendar.jalali);
    map[kMonthsCkbJalali[i]] = _MonthSpec(i + 1, AppCalendar.jalali);
    map[kMonthsFaGregorian[i]] = _MonthSpec(i + 1, AppCalendar.gregorian);
    map[kMonthsCkbGregorian[i]] = _MonthSpec(i + 1, AppCalendar.gregorian);
  }
  return map;
}

int _parseLocalizedInt(String s) {
  var value = 0;
  for (final ch in s.split('')) {
    final code = ch.codeUnitAt(0);
    int digit;
    if (code >= 0x30 && code <= 0x39) {
      digit = code - 0x30;
    } else if (code >= 0x06F0 && code <= 0x06F9) {
      digit = code - 0x06F0;
    } else if (code >= 0x0660 && code <= 0x0669) {
      digit = code - 0x0660;
    } else {
      continue;
    }
    value = value * 10 + digit;
  }
  return value;
}

int _gregMonthLength(int y, int m) {
  const lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  if (m == 2) {
    final leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    return leap ? 29 : 28;
  }
  return lengths[m - 1];
}

bool _validDate(AppCalendar cal, int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1) return false;
  if (cal == AppCalendar.jalali) {
    if (y < 1200 || y > 1600) return false;
    return d <= Jalali(y, m, 1).monthLength();
  }
  if (y < 1900 || y > 2100) return false;
  return d <= _gregMonthLength(y, m);
}

List<int> _convertYmd(AppCalendar from, AppCalendar to, int y, int m, int d) {
  if (from == to) return [y, m, d];
  if (from == AppCalendar.jalali) {
    return Jalali(y, m, d).toGregorian();
  }
  final j = Jalali.fromGregorian(y, m, d);
  return [j.jy, j.jm, j.jd];
}

String convertDatesInText(
  String text, {
  required AppCalendar from,
  required AppCalendar to,
  AppLang? lang,
}) {
  final useLang = lang ?? currentLang;
  const digitClass = '[0-9۰-۹٠-٩]';
  var out = text;

  // ۱) تاریخ با نام ماه: «۱۵ دی ۱۴۰۵» / «٥ی کانوونی دووەم ٢٠٢٧»
  final monthNames = _monthLookup.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final monthAlt = monthNames.map(RegExp.escape).join('|');
  final reName = RegExp(
      '($digitClass{1,2})\\s*(?:ی\\s*)?($monthAlt)(?:ی)?(?:\\s*[,،]?\\s*($digitClass{3,4}))?');
  out = out.replaceAllMapped(reName, (match) {
    final spec = _monthLookup[match.group(2)!];
    if (spec == null || spec.cal != from) return match.group(0)!;
    final d = _parseLocalizedInt(match.group(1)!);
    final yGroup = match.group(3);
    final y = yGroup != null
        ? _parseLocalizedInt(yGroup)
        : (from == AppCalendar.jalali
            ? Jalali.now().jy
            : DateTime.now().year);
    if (!_validDate(from, y, spec.month, d)) return match.group(0)!;
    final t = _convertYmd(from, to, y, spec.month, d);
    return _prettyDate(to, useLang, t[0], t[1], t[2]);
  });

  // ۲) تاریخ عددی کامل: ۱۴۰۵/۱۰/۱۵ یا 2027-01-05
  final reNum = RegExp(
      '($digitClass{3,4})[/\\-.]([0-9۰-۹٠-٩]{1,2})[/\\-.]([0-9۰-۹٠-٩]{1,2})');
  out = out.replaceAllMapped(reNum, (match) {
    final y = _parseLocalizedInt(match.group(1)!);
    final m = _parseLocalizedInt(match.group(2)!);
    final d = _parseLocalizedInt(match.group(3)!);
    if (!_validDate(from, y, m, d)) return match.group(0)!;
    final t = _convertYmd(from, to, y, m, d);
    return _prettyDate(to, useLang, t[0], t[1], t[2]);
  });
  return out;
}

// ---------------------------------------------------------------------------
// برگهٔ تنظیمات زبان و تقویم
// ---------------------------------------------------------------------------

Future<void> showLocaleSettingsSheet(BuildContext context) async {
  if (kI18nDisabled) return;
  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) {
      return ValueListenableBuilder<LocalePrefs>(
        valueListenable: localePrefs,
        builder: (ctx2, prefs, _) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('زبان و تقویم'),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    tr('زبان برنامه'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  RadioListTile<AppLang>(
                    value: AppLang.fa,
                    groupValue: prefs.lang,
                    title: const Text('فارسی'),
                    onChanged: (v) {
                      if (v != null) setAppLang(v);
                    },
                  ),
                  RadioListTile<AppLang>(
                    value: AppLang.ckb,
                    groupValue: prefs.lang,
                    title: const Text('کوردیی ناوەندی'),
                    onChanged: (v) {
                      if (v != null) setAppLang(v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr('تقویم تاریخ‌ها'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  RadioListTile<AppCalendar>(
                    value: AppCalendar.jalali,
                    groupValue: prefs.calendar,
                    title: Text(tr('شمسی')),
                    onChanged: (v) {
                      if (v != null) setAppCalendar(v);
                    },
                  ),
                  RadioListTile<AppCalendar>(
                    value: AppCalendar.gregorian,
                    groupValue: prefs.calendar,
                    title: Text(tr('میلادی')),
                    onChanged: (v) {
                      if (v != null) setAppCalendar(v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr('پیش‌فرض بر اساس زبان است و می‌توانید جدا تغییر دهید.'),
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr('تغییر زبان یا تقویم، فوراً روی همهٔ برنامه اعمال می‌شود.'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// درِ ورودی برنامه: در اولین اجرا از کاربر می‌خواهد زبانش را انتخاب کند
/// (بعد از انتخاب، دیگر نمایش داده نمی‌شود). هر دو زبان روی همین صفحه
/// نوشته شده‌اند تا کاربر قبل از انتخاب هم بتواند بخواند.
class LanguageGate extends StatefulWidget {
  final Widget child;
  const LanguageGate({super.key, required this.child});

  @override
  State<LanguageGate> createState() => _LanguageGateState();
}

class _LanguageGateState extends State<LanguageGate> {
  bool _loaded = false;
  bool _hasLang = false;
  AppLang _sel = AppLang.fa;

  @override
  void initState() {
    super.initState();
    loadLocalePrefs().then((has) {
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _hasLang = has;
        _sel = localePrefs.value.lang;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (kI18nDisabled || (_loaded && _hasLang)) return widget.child;
    if (!_loaded) {
      return const Scaffold(
          body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'زبان خود را انتخاب کنید',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'زمانەکەت هەڵبژێرە',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 24),
                RadioListTile<AppLang>(
                  value: AppLang.fa,
                  groupValue: _sel,
                  title: const Text('فارسی'),
                  subtitle: const Text('تقویم شمسی'),
                  onChanged: (v) {
                    if (v != null) setState(() => _sel = v);
                  },
                ),
                RadioListTile<AppLang>(
                  value: AppLang.ckb,
                  groupValue: _sel,
                  title: const Text('کوردیی ناوەندی'),
                  subtitle: const Text('ساڵنامەی زایینی'),
                  onChanged: (v) {
                    if (v != null) setState(() => _sel = v);
                  },
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () async {
                    await setAppLang(_sel);
                    if (!mounted) return;
                    setState(() => _hasLang = true);
                  },
                  child: const Text('ادامه / بەردەوامبوون'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bilingual text classifiers. Status/title strings elsewhere in the app are
// produced via tr(), so runtime checks must match BOTH the fa and the ckb
// wording. Centralised here (i18n.dart is coverage-gate exempt).
bool _hasAny(String s, List<String> frags) => frags.any(s.contains);

/// sync/update status currently means "working on it"
bool statusLooksBusy(String s) => _hasAny(s, ['در حال', 'خەریک']);

/// sync/update status means "up to date / done ok"
bool statusLooksOk(String s) =>
    s.contains('✓') || _hasAny(s, ['به‌روز است', 'نوێیە']);

/// sync/update status means an error occurred
bool statusLooksError(String s) =>
    _hasAny(s, ['نشد', 'خطا', 'نیست', 'نەدرا', 'هەڵە', 'نییە']);

/// update status means installation is in progress/done
bool statusLooksInstalling(String s) => _hasAny(s, ['نصب', 'دامەزراندن']);

/// a just-sent confirmation message (e.g. OTP sent)
bool statusLooksSent(String s) => _hasAny(s, ['ارسال شد', 'نێردرا']);

/// platform descriptor refers to a web browser
bool labelLooksWebBrowser(String s) {
  final t = s.toLowerCase();
  return t.contains('web') || t.contains('مرورگر') || t.contains('وێبگەڕ');
}

/// admin DM-channel title sentinel (produced via tr('پیام به مدیر'))
bool isAdminDmTitle(String s) => s == 'پیام به مدیر' || s == tr('پیام به مدیر');

/// admin-reply message title prefix (produced via tr('پاسخ مدیر'))
bool isAdminReplyTitle(String s) =>
    s.startsWith('پاسخ مدیر') || s.startsWith('وەڵامی بەڕێوەبەر');

/// report-ish subject/body keywords (fa + ckb) for admin inbox classification
bool textLooksLikeReport(String s) => _hasAny(s, [
      'گزارش', 'مغایرت', 'مشکل', 'اصلاح',
      'ڕاپۆرت', 'ناکۆکی', 'کێشە', 'چاککردنەوە',
    ]);

/// Classify an admin-inbox message: 'report' | 'warn' | 'request' | 'general'
String adminKindCode(String title, String body) {
  final all = '$title$body'.toLowerCase();
  if (textLooksLikeReport(all)) return 'report';
  if (_hasAny(all, [
    'هشدار', 'ورود', 'مسدود', 'چند دستگاه',
    'ئاگاداری', 'چوونەژوورەوە', 'قەدەغەکراو', 'چەند ئامێر',
  ])) {
    return 'warn';
  }
  if (_hasAny(all, [
    'درخواست', 'کنند', 'احراز',
    'داواکاری', 'بکەن', 'پشتڕاستکردنەوە',
  ])) {
    return 'request';
  }
  return 'general';
}
