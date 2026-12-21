// آزمون‌های موتور تک‌تک «نوه‌های میرمحمدخان» (۱۱۶.۲۳) و قواعد صندوق‌ها:
// فقط سمت پدری، صندوق اختیاری بدون قسط/عقب‌افتادگی، اضطراریِ اجباریِ
// یک‌بارمصرف، قسط عقب‌افتاده فقط برای ماهیانه، و مدیران صندوق.
import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/funds.dart';
import 'package:flutter_test/flutter_test.dart';

Person _person(String id,
        {String fatherId = '',
        String motherId = '',
        String gender = 'Male',
        int? rd}) =>
    Person(
      id: id,
      name: id,
      given: '',
      surnameNow: '',
      surnameAtBirth: '',
      nickname: '',
      gender: gender,
      deceased: false,
      fatherId: fatherId,
      motherId: motherId,
      partnerId: '',
      partnerName: '',
      birthYear: '',
      birthPlace: '',
      bio: '',
      mobile: '',
      address: '',
      profession: '',
      rootDistance: rd,
      importRd: rd,
    );

void main() {
  group('موتور تک‌تک نوه‌های میرمحمدخان', () {
    Map<String, Person> seed() => {
          'START': _person('START'),
          // زنجیرهٔ پدری سالم
          'A': _person('A', fatherId: 'START'),
          'B': _person('B', fatherId: 'A'),
          'F': _person('F', fatherId: 'A', gender: 'Female'),
          // لینک بالادستی خراب ولی در ورود داده تأیید شده (rd ذخیره‌شده)
          'V': _person('V', fatherId: 'GONE', rd: 9),
          // مرد بدون زنجیره
          'C': _person('C', fatherId: ''),
          // فقط از طرف مادر — نباید حساب شود
          'M': _person('M', motherId: 'START', fatherId: ''),
        };

    test('فقط پدری حساب می‌شود؛ مادری هرگز نه', () {
      final r = AppData.paternalAuditPure(seed());
      expect(r['live'], 4); // START, A, B, F
      expect(r['verified'], 1); // V (تأیید ورود داده)
      expect(r['count'], 5); // مجموع دقیق
      expect(r['deadMale'], 2); // C و M (مادری نه)
    });

    test('چرخه در لینک پدرها بی‌نهایت نمی‌شود', () {
      final cyc = {
        'START': _person('START'),
        'X': _person('X', fatherId: 'Y'),
        'Y': _person('Y', fatherId: 'X'),
      };
      final r = AppData.paternalAuditPure(cyc);
      expect(r['count'], 1); // فقط START
    });

    test('آمار عمق زنجیره‌ها جمع‌شان با تعداد زنده یکی است', () {
      final r = AppData.paternalAuditPure(seed());
      final depths = (r['depths'] as Map).cast<int, int>();
      final sum = depths.values.fold<int>(0, (a, b) => a + b);
      expect(sum, r['live']);
    });
  });

  group('قواعد صندوق‌ها', () {
    FundDef monthly({bool alwaysOpen = false, bool mandatory = false}) =>
        FundDef(
          id: 'f1',
          title: 'صندوق',
          kind: 'monthly',
          alwaysOpen: alwaysOpen,
          mandatory: mandatory,
          payWindowDays: 1,
          t: DateTime(2020, 1, 5).millisecondsSinceEpoch,
          memberFrom: {'u1': ''},
        );

    test('صندوق اختیاری نه تعهدی دارد نه قسط عقب‌افتاده', () {
      final f = monthly(alwaysOpen: true);
      expect(FundRegistry.obligatedPeriods(f, 'u1'), isEmpty);
      expect(FundRegistry.overdueCount(f, 'u1'), 0);
      expect(FundRegistry.canPay(f, '2026-01'), isTrue);
    });

    test('قسط عقب‌افتاده فقط برای ماهیانهٔ اجباری', () {
      final f = monthly();
      // ماه‌های گذشته (مهلت ۱ روز) قطعاً گذشته‌اند
      expect(FundRegistry.overdueCount(f, 'u1'), greaterThan(0));
      final occ = FundDef(
          id: 'f2',
          title: 'اضطراری',
          kind: 'occasion',
          mandatory: true,
          deadlineTs: DateTime(2026, 2, 10).millisecondsSinceEpoch,
          allMembers: true,
          t: DateTime(2026, 2, 1).millisecondsSinceEpoch);
      expect(FundRegistry.overdueCount(occ, 'u1'), 0);
      expect(FundRegistry.obligatedPeriods(occ, 'u1'),
          ['2026-02']); // تعهد یک‌بارمصرف
    });

    test('اضطراریِ اختیاری تعهدی ندارد و برای غیرعضو هم خالی است', () {
      final opt = FundDef(
          id: 'f3',
          title: 'اختیاری',
          kind: 'occasion',
          mandatory: false,
          deadlineTs: DateTime(2026, 2, 10).millisecondsSinceEpoch,
          allMembers: true,
          t: DateTime(2026, 2, 1).millisecondsSinceEpoch);
      expect(FundRegistry.obligatedPeriods(opt, 'u1'), isEmpty);

      final membersOnly = FundDef(
          id: 'f4',
          title: 'فقط اعضا',
          kind: 'occasion',
          mandatory: true,
          deadlineTs: DateTime(2026, 2, 10).millisecondsSinceEpoch,
          allMembers: false,
          memberIds: ['someone-else'],
          t: DateTime(2026, 2, 1).millisecondsSinceEpoch);
      expect(FundRegistry.obligatedPeriods(membersOnly, 'u1'), isEmpty);
      expect(FundRegistry.obligatedPeriods(membersOnly, 'someone-else'),
          ['2026-02']);
    });

    test('مدیر صندوق: سازنده، مدیر منصوب‌شده و ادمین', () {
      final f = FundDef(
          id: 'f5',
          title: 'x',
          managerId: 'creator',
          managerIds: ['m1', 'm2'],
          t: 1);
      expect(FundRegistry.isManager(f, 'creator'), isTrue);
      expect(FundRegistry.isManager(f, 'm1'), isTrue);
      expect(FundRegistry.isManager(f, 'stranger'), isFalse);
      expect(FundRegistry.isManager(f, 'stranger', isAdmin: true), isTrue);
      expect(FundRegistry.isManager(f, ''), isFalse);
      f.managerIds.remove('m1');
      expect(FundRegistry.isManager(f, 'm1'), isFalse); // حذف = سلب امکانات
    });

    test('برچسب دورهٔ شمسی درست است نه ۱۸۰۴ (باگ تقویم)', () {
      // فرمول دستی قدیمی برای ۲۰۲۶ سال ۱۸۰۴ و ماه نامعتبر می‌داد
      expect(FundRegistry.faPeriodLabel('2026-12'), 'آذر ۱۴۰۵');
      expect(FundRegistry.faPeriodLabel('2026-01'), 'دی ۱۴۰۴');
      expect(FundRegistry.faPeriodLabel('2026-03'), 'اسفند ۱۴۰۴');
      expect(FundRegistry.faPeriodLabel('2026-04'), 'فروردین ۱۴۰۵');
      expect(FundRegistry.faPeriodLabel('2026-12').contains('۱۸۰۴'), isFalse);
    });

    test('تاریخ شمسی نمایشی و CSV با موتور تولد یکی است', () {
      // ۱ فروردین ۱۴۰۵ = ۲۱ مارس ۲۰۲۶
      final nowruz = DateTime(2026, 3, 21);
      expect(FundRegistry.faJalaliDate(nowruz), '۱۴۰۵/۱/۱');
      expect(FundRegistry.faJalaliDM(nowruz), '۱/۱');
      expect(FundRegistry.jalaliDate(nowruz), '1405/01/01');
    });

    test('فیلدهای جدید در ذخیره و بازخوانی JSON می‌مانند', () {
      final f = FundDef(
          id: 'f6',
          title: 'اضطراری',
          kind: 'occasion',
          mandatory: true,
          managerIds: ['a', 'b'],
          alwaysOpen: false,
          t: 42);
      final back = FundDef.fromJson(f.toJson());
      expect(back.mandatory, isTrue);
      expect(back.managerIds, ['a', 'b']);
      expect(back.alwaysOpen, isFalse);
      expect(back.kind, 'occasion');
      // صندوق‌های پیش‌فرض اختیاری هم درست خوانده می‌شوند
      final seedJson =
          FundDef(id: 'khayrat', title: 'خیرات', alwaysOpen: true, t: 1)
              .toJson();
      expect(FundDef.fromJson(seedJson).alwaysOpen, isTrue);
      expect(FundDef.fromJson(seedJson).managerIds, isEmpty);
    });
  });
}
