import 'package:bagzadeh_baneh/i18n.dart';
import 'package:bagzadeh_baneh/i18n_strings.dart';
import 'package:bagzadeh_baneh/jalali.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Jalali conversion anchors', () {
    test('Nowruz 1403 == 2024-03-20', () {
      final j = Jalali.fromGregorian(2024, 3, 20);
      expect([j.jy, j.jm, j.jd], [1403, 1, 1]);
      expect(Jalali(1403, 1, 1).toGregorian(), [2024, 3, 20]);
    });

    test('15 Dey 1405 == 2027-01-05', () {
      expect(Jalali(1405, 10, 15).toGregorian(), [2027, 1, 5]);
      final j = Jalali.fromGregorian(2027, 1, 5);
      expect([j.jy, j.jm, j.jd], [1405, 10, 15]);
    });

    test('leap years: 1403 leap, 1404 common', () {
      expect(Jalali(1403, 1, 1).isLeapYear(), isTrue);
      expect(Jalali(1404, 1, 1).isLeapYear(), isFalse);
      expect(Jalali(1403, 12, 1).monthLength(), 30);
      expect(Jalali(1404, 12, 1).monthLength(), 29);
    });

    test('round trip over 1900..2100 (every 37th day)', () {
      var d = DateTime(1900, 1, 1);
      final end = DateTime(2100, 12, 31);
      var count = 0;
      while (d.isBefore(end)) {
        final j = Jalali.fromGregorian(d.year, d.month, d.day);
        final g = j.toGregorian();
        expect(g, [d.year, d.month, d.day], reason: 'round trip failed at $d');
        d = d.add(const Duration(days: 37));
        count++;
      }
      expect(count, greaterThan(1000));
    });
  });

  group('digits follow language', () {
    test('fa digits', () {
      localePrefs.value =
          const LocalePrefs(lang: AppLang.fa, calendar: AppCalendar.jalali);
      expect(localizeDigits('1405/12'), '۱۴۰۵/۱۲');
    });

    test('ckb arabic-indic digits', () {
      localePrefs.value = const LocalePrefs(
          lang: AppLang.ckb, calendar: AppCalendar.gregorian);
      expect(localizeDigits('1405'), '١٤٠٥');
    });

    tearDown(() {
      localePrefs.value = const LocalePrefs();
    });
  });

  group('free-text date conversion', () {
    test('jalali month name -> gregorian (ckb)', () {
      final out = convertDatesInText(
        'جلسه 15 دی 1405 برگزار می‌شود',
        from: AppCalendar.jalali,
        to: AppCalendar.gregorian,
        lang: AppLang.ckb,
      );
      expect(out, contains('کانوونی دووەم'));
      expect(out, contains('٢٠٢٧'));
    });

    test('gregorian numeric -> jalali (fa)', () {
      final out = convertDatesInText(
        'x 2027/01/05 y',
        from: AppCalendar.gregorian,
        to: AppCalendar.jalali,
        lang: AppLang.fa,
      );
      expect(out, contains('دی'));
      expect(out, contains('۱۴۰۵'));
    });

    test('invalid/ambiguous numbers are left untouched', () {
      const input = 'قیمت 1200/50/10 تومان';
      final out = convertDatesInText(
        input,
        from: AppCalendar.jalali,
        to: AppCalendar.gregorian,
        lang: AppLang.fa,
      );
      expect(out, input);
    });
  });

  group('catalog completeness', () {
    test('every entry non-empty and placeholders match', () {
      expect(kCkbStrings.length, greaterThanOrEqualTo(2500));
      final ph = RegExp(r'\{(\d+)\}');
      for (final e in kCkbStrings.entries) {
        expect(e.value.trim(), isNotEmpty, reason: e.key);
        final a = ph.allMatches(e.key).map((m) => m.group(1)).toList()
          ..sort();
        final b = ph.allMatches(e.value).map((m) => m.group(1)).toList()
          ..sort();
        expect(b, a, reason: e.key);
      }
    });

    test('tr: fa passthrough, ckb translation, unknown fallback', () {
      localePrefs.value = const LocalePrefs(lang: AppLang.fa);
      expect(tr('تنظیمات'), 'تنظیمات');
      localePrefs.value = const LocalePrefs(lang: AppLang.ckb);
      expect(tr('تنظیمات'), 'ڕێکخستنەکان');
      expect(tr('رشته‌ای که ترجمه ندارد'), 'رشته‌ای که ترجمه ندارد');
      localePrefs.value = const LocalePrefs();
    });
  });
}
