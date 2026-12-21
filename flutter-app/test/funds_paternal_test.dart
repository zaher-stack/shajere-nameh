// آزمون‌های موتور تک‌تک «نوه‌های میرمحمدخان» (۱۱۶.۲۳) و قواعد صندوق‌ها:
// فقط سمت پدری، صندوق اختیاری بدون قسط/عقب‌افتادگی، اضطراریِ اجباریِ
// یک‌بارمصرف، قسط عقب‌افتاده فقط برای ماهیانه، و مدیران صندوق.
import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/funds.dart';
import 'package:bagzadeh_baneh/privacy.dart';
import 'package:bagzadeh_baneh/security_settings.dart';
import 'package:flutter_test/flutter_test.dart';

Person _person(String id,
        {String fatherId = '',
        String motherId = '',
        String gender = 'Male',
        String birthYear = '',
        bool deceased = false,
        String surnameNow = '',
        String surnameAtBirth = '',
        int? rd}) =>
    Person(
      id: id,
      name: id,
      given: '',
      surnameNow: surnameNow,
      surnameAtBirth: surnameAtBirth,
      nickname: '',
      gender: gender,
      deceased: deceased,
      fatherId: fatherId,
      motherId: motherId,
      partnerId: '',
      partnerName: '',
      birthYear: birthYear,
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

  group('امنیت دیدن اطلاعات (تنظیمات مدیر)', () {
    test('حالت «فقط خانم‌ها»: مردان آزاد، خانم‌ها تا درجه', () {
      final data = AppData.instance;
      data.persons = {
        'me': _person('me'),
        'son': _person('son', fatherId: 'me'),
        'wNear': _person('wNear', gender: 'Female', fatherId: 'son'),
        'manMid': _person('manMid', fatherId: 'wNear'),
        'wFar': _person('wFar', gender: 'Female', fatherId: 'manMid'),
        'wFarther': _person('wFarther', gender: 'Female', fatherId: 'wFar'),
        'manDeeper': _person('manDeeper', fatherId: 'wFarther'),
      };
      data.children = {
        'me': ['son'],
        'son': ['wNear'],
        'wNear': ['manMid'],
        'manMid': ['wFar'],
        'wFar': ['wFarther'],
        'wFarther': ['manDeeper'],
      };
      final s = SecuritySettings.I;
      s.apply({'mode': 'women', 'degree': 4, 'clo': true, 'cd': 4, 't': 1});

      // خانم‌ها: درجه ۲ آزاد، درجه ۵ مسدود
      expect(canViewFull(data.persons['wNear']!, 'me', false), isTrue);
      expect(canViewFull(data.persons['wFarther']!, 'me', false), isFalse);
      // مردان: بدون محدودیت درجه (حتی درجهٔ ۶)
      expect(canViewFull(data.persons['manDeeper']!, 'me', false), isTrue);

      // درجهٔ ۰ = بدون محدودیت برای همه
      s.degree = 0;
      expect(canViewFull(data.persons['wFarther']!, 'me', false), isTrue);

      // حالت کلاسیک «همه»: مردِ دور هم مسدود می‌شود
      s.apply({'mode': 'all', 'degree': 4, 'clo': true, 'cd': 4, 't': 1});
      expect(canViewFull(data.persons['manDeeper']!, 'me', false), isFalse);
      expect(canViewFull(data.persons['wFar']!, 'me', false), isTrue);

      // شماره/نشانی: قانون جداگانه — درجه ۲ → درجه ۳ مسدود
      s.apply({'mode': 'women', 'degree': 4, 'clo': true, 'cd': 2, 't': 1});
      expect(canViewContact(data.persons['wNear']!, 'me', false), isTrue);
      expect(canViewContact(data.persons['manMid']!, 'me', false), isFalse);
      // خاموش = آزاد برای همه
      s.contactLimitOn = false;
      expect(canViewContact(data.persons['manMid']!, 'me', false), isTrue);

      s.apply({'mode': 'women', 'degree': 4, 'clo': true, 'cd': 4, 't': 0});
      data.persons = {};
      data.children = {};
    });
  });

  group('آمار شاخه/نوه/نسل', () {
    test('personStats جنسیت و زنده/فوتی را می‌شمارد', () {
      final list = [
        _person('a', gender: 'Male'),
        _person('b', gender: 'Male', deceased: true),
        _person('c', gender: 'Female'),
        _person('d', gender: 'Female', deceased: true),
        _person('e', gender: ''),
      ];
      final s = AppData.personStats(list);
      expect(s['total'], 5);
      expect(s['male'], 2);
      expect(s['female'], 2);
      expect(s['other'], 1);
      expect(s['live'], 3);
      expect(s['dead'], 2);
    });

    test('subtreeIds زیرشاخه و paternalIdSet زنجیرهٔ پدری را جمع می‌کند', () {
      final data = AppData.instance;
      data.persons = {
        'START': _person('START'),
        'A': _person('A', fatherId: 'START'),
        'B': _person('B', fatherId: 'A'),
        'C': _person('C', fatherId: 'A'),
        // لینک خراب ولی تأییدشده در ورود داده — باید جزو نوه‌ها باشد
        'V': _person('V', fatherId: 'GONE', rd: 9),
        // فقط مادری — جزو نوه‌ها نیست
        'M': _person('M', motherId: 'START', fatherId: ''),
      };
      data.children = {
        'START': ['A'],
        'A': ['B', 'C'],
      };
      expect(data.subtreeIds('A'), {'A', 'B', 'C'});
      expect(data.subtreeIds('NOPE'), isEmpty);
      expect(data.paternalIdSet(), {'START', 'A', 'B', 'C', 'V'});
      data.persons = {};
      data.children = {};
    });

    test('surnameTally فامیلی امروز را بر شهرت قدیمی ترجیح می‌دهد', () {
      final t = AppData.surnameTally([
        _person('1', surnameNow: 'تیمار', surnameAtBirth: 'کهن'),
        _person('2', surnameNow: 'تیمار'),
        _person('3', surnameNow: '', surnameAtBirth: 'کهن'),
        _person('4', surnameNow: '', surnameAtBirth: ''),
      ]);
      expect(t['تیمار'], 2);
      // نفر ۱ شهرت امروزش «تیمار» است؛ «کهن» فقط برای نفر ۳ شمرده می‌شود
      expect(t['کهن'], 1);
      expect(t.containsKey(''), isFalse);
    });
  });

  group('ترتیب فرزندان از بزرگ به کوچک', () {
    test('فرزندان بر اساس سال تولد مرتب می‌شوند؛ بی‌تاریخ آخر', () {
      final src = <String, Person>{
        'S': _person('S'),
        'old': _person('old', fatherId: 'S', birthYear: '1350'), // ≈۱۹۷۱
        'mid': _person('mid', fatherId: 'S', birthYear: '1960'), // میلادی
        'new': _person('new', fatherId: 'S', birthYear: '1370'),
        'none': _person('none', fatherId: 'S', birthYear: ''),
      };
      final map = <String, List<String>>{
        'S': ['new', 'none', 'old', 'mid']
      };
      AppData.sortChildrenByBirth(map, src);
      // 1960 میلادی (قدیمی‌تر) → 1350 شمسی (≈1971) → 1370 (≈1991) → بی‌تاریخ
      expect(map['S'], ['mid', 'old', 'new', 'none']);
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

    test('نشان قرمز «پرداخت‌نشده» با پرداخت ماه جاری برداشته می‌شود', () {
      FundRegistry.payments = [];
      // صندوقِ بازِ عادی (نه همیشگی) → نشان قرمز دارد تا پرداخت شود
      final f = monthly();
      FundRegistry.funds = [f];
      // فعال، واجد شرایط، پرداخت نشده → نشان قرمز
      expect(FundRegistry.dueFor(f, 'u1'), isTrue);
      expect(FundRegistry.hasDueFor('u1'), isTrue);
      // پرداخت ماه جاری ثبت شد → نشان برداشته می‌شود
      final cur = FundRegistry.periodOf(DateTime.now());
      FundRegistry.payments = [
        PaymentRecord(
            id: 'p1',
            reqId: '',
            fundId: 'f1',
            payerId: 'u1',
            amount: 1000,
            refId: 'r1',
            ts: 1,
            status: 'ok',
            period: cur)
      ];
      expect(FundRegistry.dueFor(f, 'u1'), isFalse);
      expect(FundRegistry.hasDueFor('u1'), isFalse);
      FundRegistry.payments = [];
      FundRegistry.funds = [];
    });

    test('صندوق همیشگی (خیرات/سرفطره/زکات) هرگز نشان قرمز ندارد', () {
      FundRegistry.payments = [];
      final f = monthly(alwaysOpen: true);
      FundRegistry.funds = [f];
      // قاعدهٔ کاربر: صندوق‌های همیشگی نوتیف/نقطهٔ قرمز نمی‌گیرند
      expect(FundRegistry.dueFor(f, 'u1'), isFalse);
      expect(FundRegistry.hasDueFor('u1'), isFalse);
      FundRegistry.funds = [];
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
