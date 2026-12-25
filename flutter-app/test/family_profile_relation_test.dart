// آزمون‌های ویژگی‌های جدید: شرح نوشتاری خانواده، خانوادهٔ مستقیم در نسبت،
// ترتیب نقطه‌های اشتراک (پدری ← ترکیبی ← مادری)، جملهٔ لنگر و کارت پروفایل خانه.
import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/kinship.dart';
import 'package:bagzadeh_baneh/relation_paths.dart';
import 'package:bagzadeh_baneh/screens/person_screen.dart';
import 'package:bagzadeh_baneh/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Person _p(String id,
        {String fatherId = '',
        String motherId = '',
        String gender = 'Male',
        String name = '',
        String partnerId = '',
        bool deceased = false}) =>
    Person(
      id: id,
      name: name.isEmpty ? id : name,
      given: name.isEmpty ? id : name,
      surnameNow: '',
      surnameAtBirth: '',
      nickname: '',
      gender: gender,
      deceased: deceased,
      fatherId: fatherId,
      motherId: motherId,
      partnerId: partnerId,
      partnerName: '',
      birthYear: '',
      birthPlace: '',
      bio: '',
      mobile: '',
      address: '',
      profession: '',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppData data;
  setUp(() async {
    Session.reset();
    data = AppData.instance;
    data.ensureLoaded();
    data.clans = <SubClan>[];
    data.events = <Map<String, dynamic>>[];
    await data.replacePersons(<String, Person>{});
  });

  group('isDirectFamily', () {
    test('پدر/فرزند، برادر/خواهر کامل و ناتنی خانوادهٔ مستقیم‌اند', () async {
      await data.replacePersons(<String, Person>{
        'f': _p('f'),
        'm': _p('m', gender: 'Female'),
        'me': _p('me', fatherId: 'f', motherId: 'm'),
        'bro': _p('bro', fatherId: 'f', motherId: 'm'),
        'half': _p('half', fatherId: 'f'),
        'cousin': _p('cousin', fatherId: 'f2'),
        'f2': _p('f2'),
      });
      final me = data.byId('me')!;
      expect(isDirectFamily(me, data.byId('f')!), isTrue,
          reason: 'پدر');
      expect(isDirectFamily(me, data.byId('m')!), isTrue,
          reason: 'مادر');
      expect(isDirectFamily(me, data.byId('bro')!), isTrue,
          reason: 'برادر کامل');
      expect(isDirectFamily(me, data.byId('half')!), isTrue,
          reason: 'برادر ناتنی');
      expect(isDirectFamily(me, data.byId('cousin')!), isFalse,
          reason: 'پسرعمو خانوادهٔ مستقیم نیست');
      expect(isDirectFamily(me, data.byId('f2')!), isFalse,
          reason: 'پدربزرگ خانوادهٔ مستقیم نیست');
    });
  });

  group('خانوادهٔ مستقیم: مسیر اتصال درست و بدون برچسب ازدواجی', () {
    test('مسیر اتصال فرزند، نام پدر را درست می‌گوید نه خودِ فرزند را',
        () async {
      await data.replacePersons(<String, Person>{
        'G': _p('G'),
        'F': _p('F', fatherId: 'G'),
        'ME': _p('ME', fatherId: 'F'),
        'S': _p('S', fatherId: 'ME'),
      });
      final k = kinship(data.byId('ME')!, data.byId('S')!, you: 'شما');
      expect(k.explanation, contains('مسیر اتصال: S فرزندِ ME است.'),
          reason: 'باید از فرزند به پدر جلو برود، نه برعکس');
      expect(k.explanation, isNot(contains('S فرزندِ S')),
          reason: 'هرگز فرزند نباید فرزندِ خودش نامیده شود');
    });

    test('والدِ واقعی با وجود ازدواج والدین، پدرخوانده/نامادری نمی‌شود',
        () async {
      await data.replacePersons(<String, Person>{
        'G': _p('G'),
        'F': _p('F', fatherId: 'G', partnerId: 'M'),
        'M': _p('M', gender: 'Female', fatherId: 'G', partnerId: 'F'),
        'ME': _p('ME', fatherId: 'F', motherId: 'M'),
      });
      final me = data.byId('ME')!;
      final kf = kinship(me, data.byId('F')!, you: 'شما');
      expect(kf.explanation, contains('پدر شماست'),
          reason: 'نسبت خونی پدر باید بیاید');
      expect(kf.explanation, isNot(contains('پدرخوانده')),
          reason: 'پدر واقعی نباید پدرخوانده نامیده شود');
      final km = kinship(me, data.byId('M')!, you: 'شما');
      expect(km.explanation, contains('مادر شماست'),
          reason: 'نسبت خونی مادر باید بیاید');
      expect(km.explanation, isNot(contains('نامادری')),
          reason: 'مادر واقعی نباید نامادری نامیده شود');
    });
  });

  group('جملهٔ لنگر در نسبت', () {
    test('پسرخالهٔ پدرم: term و لنگر پدری', () async {
      // GG → G (مادرِ پدرم) + A ؛ G → F (پدرم) ؛ A → U (هدف)
      await data.replacePersons(<String, Person>{
        'GG': _p('GG'),
        'G': _p('G', motherId: 'GG', gender: 'Female'),
        'A': _p('A', motherId: 'GG', gender: 'Female'),
        'F': _p('F', motherId: 'G'),
        'ME': _p('ME', fatherId: 'F'),
        'U': _p('U', motherId: 'A'),
      });
      final k = kinship(data.byId('ME')!, data.byId('U')!, you: 'شما');
      expect(k.term, contains('پسر خاله'));
      expect(k.explanation, contains('خالهِ F (پدرِ شما)'),
          reason: 'جملهٔ لنگر: مادرِ او خالهٔ پدر شماست');
      expect(k.explanation, contains('مادرِ U'));
    });

    test('مادربزرگ‌ها خواهرند: توضیح باید خواهریِ مادربزرگ‌ها را بگوید',
        () async {
      await data.replacePersons(<String, Person>{
        'GG': _p('GG'),
        'G1': _p('G1', motherId: 'GG', gender: 'Female'),
        'G2': _p('G2', motherId: 'GG', gender: 'Female'),
        'F1': _p('F1', motherId: 'G1'),
        'F2': _p('F2', motherId: 'G2'),
        'ME': _p('ME', fatherId: 'F1'),
        'HIM': _p('HIM', fatherId: 'F2'),
      });
      final k = kinship(data.byId('ME')!, data.byId('HIM')!, you: 'شما');
      expect(k.explanation, contains('خواهر هستند'),
          reason: 'G1 و G2 خواهرند');
      expect(k.explanation, contains('پدرِ HIM'),
          reason: 'لنگر: پدرِ او باید بیاید');
      expect(k.explanation, contains('پدرِ شما'));
    });

    test('پدرها پسرخاله‌اند: لنگر پدر-پدر با ا term پسرخاله', () async {
      await data.replacePersons(<String, Person>{
        'GGG': _p('GGG'),
        'M1': _p('M1', motherId: 'GGG', gender: 'Female'),
        'M2': _p('M2', motherId: 'GGG', gender: 'Female'),
        'F1': _p('F1', motherId: 'M1'),
        'F2': _p('F2', motherId: 'M2'),
        'ME': _p('ME', fatherId: 'F1'),
        'HIM': _p('HIM', fatherId: 'F2'),
      });
      final k = kinship(data.byId('ME')!, data.byId('HIM')!, you: 'شما');
      expect(k.explanation, contains('پسر خاله'),
          reason: 'پدرها پسرخاله‌اند');
      expect(k.explanation, contains('F2 (پدرِ HIM) پسر خالهِ F1 (پدرِ شما) است'),
          reason: 'جملهٔ لنگر دقیق: نسبت پدرها صریح بیاید');
    });
  });

  group('buildFamilyProse — شرح نوشتاری خانواده', () {
    test('برای خودتان با همهٔ جزئیات: پدر، پدربزرگ، نسل مادری، خواهران',
        () async {
      await data.replacePersons(<String, Person>{
        'GG': _p('GG', name: 'آغال بگ'),
        'PGF': _p('PGF', fatherId: 'GG', name: 'محمد بگ'),
        'F': _p('F', fatherId: 'PGF', name: 'ظاهر بگ'),
        'MGFF': _p('MGFF', name: 'محمد صالح بگ'),
        'MGF': _p('MGF', fatherId: 'MGFF', name: 'صبری'),
        'MGMF': _p('MGMF', name: 'احمد خان'),
        'MGM': _p('MGM', fatherId: 'MGMF', gender: 'Female', name: 'بهار خانم'),
        'M': _p('M', fatherId: 'MGF', motherId: 'MGM', gender: 'Female',
            name: 'خاتون آزادی'),
        'B1': _p('B1', fatherId: 'F', motherId: 'M', name: 'علی'),
        'S1': _p('S1', fatherId: 'F', motherId: 'M', gender: 'Female',
            name: 'زهرا'),
        'S2': _p('S2', fatherId: 'F', motherId: 'M', gender: 'Female',
            name: 'مریم'),
        'ME': _p('ME', fatherId: 'F', motherId: 'M', name: 'رضا احمدی'),
      });
      final prose = buildFamilyProse(data.byId('ME')!, myId: 'ME');
      expect(prose, contains('شما رضا احمدی'));
      expect(prose, contains('فرزند ظاهر بگ'));
      expect(prose, contains('نوه محمد بگ (پسر آغال بگ)'));
      expect(prose, contains('فرزند خاتون آزادی'));
      expect(prose, contains('از طرف مادری'));
      expect(prose, contains('نوه صبری (پسر محمد صالح بگ)'));
      expect(prose, contains('نوه بهار خانم (دختر احمد خان)'));
      expect(prose, contains('برادر به نام‌های علی'));
      expect(prose, contains('خواهر به نام‌های'));
      expect(prose, contains('زهرا'));
      expect(prose, contains('مریم'));
      expect(prose, endsWith('دارید.'));
    });

    test('برای دیگران به سوم‌شخص و بدون «شما»', () async {
      await data.replacePersons(<String, Person>{
        'F': _p('F', name: 'ظاهر بگ'),
        'OTHER': _p('OTHER', fatherId: 'F', name: 'رضا احمدی'),
        'ME': _p('ME', name: 'من'),
      });
      final prose =
          buildFamilyProse(data.byId('OTHER')!, myId: 'ME');
      expect(prose, startsWith('رضا احمدی فرزند ظاهر بگ'));
      expect(prose, isNot(contains('شما')));
      expect(prose, endsWith('است.'));
    });
  });

  group('زوج‌های خونی + نام همسر (بندهای۵ و۶)', () {
    Future<void> seedCouple() => data.replacePersons(<String, Person>{
          'G': _p('G', name: 'جد'),
          'A': _p('A', fatherId: 'G', name: 'عموی من'),
          'B': _p('B', fatherId: 'G', name: 'عمه‌ی من'),
          'X': _p('X', fatherId: 'A', name: 'پسرعموی بزرگ', partnerId: 'Y'),
          'Y': _p('Y', fatherId: 'B', gender: 'Female',
              name: 'دخترعموی بزرگ', partnerId: 'X'),
          'C': _p('C', fatherId: 'X', motherId: 'Y', name: 'کودک'),
          'Z': _p('Z', name: 'بیگانه'),
        });

    test('bloodKinshipTerm نسبت خونی خالص زوج را می‌دهد', () async {
      await seedCouple();
      final tXY = bloodKinshipTerm(data.byId('X')!, data.byId('Y')!);
      final tYX = bloodKinshipTerm(data.byId('Y')!, data.byId('X')!);
      expect(tXY, isNotNull);
      expect(tXY, contains('دختر عمو'));
      expect(tYX, contains('پسر عمو'));
      // دو نفر نامرتبط: بدون نسبت خونی
      expect(bloodKinshipTerm(data.byId('X')!, data.byId('Z')!), isNull);
    });

    test('متن خانوادگی: نام همسر پررنگ + جملهٔ نسبت زوج و جملهٔ فرزند',
        () async {
      await seedCouple();
      final proseX = buildFamilyProse(data.byId('X')!, myId: 'X');
      expect(proseX, contains('همسر شما دخترعموی بزرگ است.'));
      expect(proseX, contains('علاوه بر زن و شوهری'));
      expect(proseX, contains('پسر عمو و دختر عموِ یکدیگر نیز هستند'));

      final proseC = buildFamilyProse(data.byId('C')!, myId: 'C');
      expect(proseC, contains('پدر و مادر شما علاوه بر زن و شوهری، '));
      expect(proseC, contains('پسر عمو و دختر عموِ یکدیگر نیز هستند'));

      // نام‌ها در بخش‌های پررنگ قرار می‌گیرند
      final spans = buildFamilyProseSpans(data.byId('C')!, myId: 'C');
      final boldNames =
          spans.where((s) => s.style?.fontWeight == FontWeight.w700);
      expect(boldNames.any((s) => (s.text ?? '').contains('پسرعموی بزرگ')),
          isTrue);
    });

    test('همسر یک‌طرفه و همسر از طریق فرزند + فرزندان در شرح خانواده نمایش داده می‌شوند', () async {
      await data.replacePersons(<String, Person>{
        'F': _p('F', name: 'پدر خانواده'),
        // فقط زن به مرد اشاره کرده (یک‌طرفه مثل ۵۵۶۶ رکورد Family Echo)
        'W': _p('W', gender: 'Female', name: 'همسر یک‌طرفه', partnerId: 'F', deceased: true),
        'S1': _p('S1', fatherId: 'F', motherId: 'W', name: 'پسر بزرگ'),
        'D1': _p('D1', fatherId: 'F', motherId: 'W', gender: 'Female', name: 'دختر بزرگ', deceased: true),
        // زوجی که هیچ‌کدام partnerId ندارند و فقط از طریق فرزند به هم وصل‌اند
        'H2': _p('H2', name: 'شوهر بدون لینک'),
        'W2': _p('W2', gender: 'Female', name: 'زن بدون لینک', deceased: true),
        'K2': _p('K2', fatherId: 'H2', motherId: 'W2', name: 'فرزند مشترک'),
      });
      final proseF = buildFamilyProse(data.byId('F')!, myId: 'F');
      expect(proseF, contains('همسر شما همسر یک‌طرفه است.'));
      expect(proseF, contains('۱ پسر به نام پسر بزرگ'));
      expect(proseF, contains('۱ دختر به نام دختر بزرگ'));

      final proseW2 = buildFamilyProse(data.byId('W2')!, myId: 'H2');
      expect(proseW2, contains('همسرش شوهر بدون لینک است.'));
      expect(proseW2, contains('۱ پسر به نام فرزند مشترک دارد.'));
    });

    test('چندهمسری: ابتدا نام همه همسران، سپس فرزندان هر همسر جداگانه نوشته می‌شود', () async {
      await data.replacePersons(<String, Person>{
        'H': _p('H', name: 'محمد سلیم'),
        'W1': _p('W1', gender: 'Female', name: 'خاتون', partnerId: 'H', deceased: true),
        'W2': _p('W2', gender: 'Female', name: 'گلچین', partnerId: 'H', deceased: true),
        'K1': _p('K1', fatherId: 'H', motherId: 'W1', name: 'سعید'),
        'K2': _p('K2', fatherId: 'H', motherId: 'W1', gender: 'Female', name: 'رعنا', deceased: true),
        'K3': _p('K3', fatherId: 'H', motherId: 'W2', gender: 'Female', name: 'کافیه', deceased: true),
      });
      final prose = buildFamilyProse(data.byId('H')!, myId: 'H');
      final iSpouses = prose.indexOf('همسران شما خاتون و گلچین هستند.');
      final iW1 = prose.indexOf('از خاتون:');
      final iW2 = prose.indexOf('از گلچین:');
      expect(iSpouses, greaterThanOrEqualTo(0));
      expect(iW1, greaterThan(iSpouses));
      expect(iW2, greaterThan(iW1));
      expect(prose.substring(iW1, iW2), contains('سعید'));
      expect(prose.substring(iW1, iW2), contains('رعنا'));
      expect(prose.substring(iW2), contains('کافیه'));
    });

    test('bloodDescCount تعداد نوه‌های خونی جدّ را می‌دهد', () async {
      await data.replacePersons(<String, Person>{
        'START': _p('START', name: 'جد'),
        'A': _p('A', fatherId: 'START', name: 'فرزند۱'),
        'B': _p('B', fatherId: 'START', name: 'فرزند۲'),
        'C': _p('C', fatherId: 'A', name: 'نوه۱'),
        'D': _p('D', fatherId: 'B', name: 'نوه۲'),
      });
      expect(data.bloodDescCount, data.persons.length);
    });
  });

  group('RelationPathsCard', () {
    Widget pumpCard(String a, String b) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RelationPathsCard(aId: a, bId: b),
            ),
          ),
        );

    testWidgets('برای برادر/خواهر هیچ نقطهٔ اشتراکی نمایش داده نمی‌شود',
        (tester) async {
      await tester.runAsync(() => data.replacePersons(<String, Person>{
        'F': _p('F'),
        'M': _p('M', gender: 'Female'),
        'A': _p('A', fatherId: 'F', motherId: 'M'),
        'B': _p('B', fatherId: 'F', motherId: 'M', gender: 'Female'),
      }));
      await tester.pumpWidget(pumpCard('A', 'B'));
      expect(find.textContaining('نقطه‌ی اشتراک'), findsNothing);
      expect(find.textContaining('عضو خانوادهٔ مستقیم'), findsOneWidget);
      expect(find.textContaining('خواهر'), findsWidgets);
    });

    testWidgets('برای پدر/فرزند هیچ نقطهٔ اشتراکی نمایش داده نمی‌شود',
        (tester) async {
      await tester.runAsync(() => data.replacePersons(<String, Person>{
        'F': _p('F'),
        'ME': _p('ME', fatherId: 'F'),
      }));
      await tester.pumpWidget(pumpCard('ME', 'F'));
      expect(find.textContaining('نقطه‌ی اشتراک'), findsNothing);
      expect(find.textContaining('عضو خانوادهٔ مستقیم'), findsOneWidget);
      expect(find.textContaining('پدر'), findsWidgets);
    });

    testWidgets('ترتیب نقطه‌های اشتراک: پدری، سپس ترکیبی، سپس مادری',
        (tester) async {
      // سه نیای مشترک مستقل: Gp (پدری)، Gx (ترکیبی)، Gm (مادری)
      await tester.runAsync(() => data.replacePersons(<String, Person>{
        'Gp': _p('Gp', gender: 'Female'),
        'Gx': _p('Gx'),
        'Gm': _p('Gm', gender: 'Female'),
        'Af': _p('Af', fatherId: 'Gx', motherId: 'Gp'),
        'Am': _p('Am', motherId: 'Gm', gender: 'Female'),
        'Bf': _p('Bf', motherId: 'Gp'),
        'Bm': _p('Bm', fatherId: 'Gx', motherId: 'Gm', gender: 'Female'),
        'A': _p('A', fatherId: 'Af', motherId: 'Am'),
        'B': _p('B', fatherId: 'Bf', motherId: 'Bm'),
      }));
      await tester.pumpWidget(pumpCard('A', 'B'));
      // نقطهٔ اشتراکِ اصلی باید پدری باشد
      expect(find.text('نقطه‌ی اشتراک از طرف پدری'), findsOneWidget);

      // باز کردن سایر مسیرها (ممکن است زیر صفحه باشد)
      final othersHeader = find.textContaining('مسیر مشترک دیگر');
      await tester.ensureVisible(othersHeader);
      await tester.pump();
      await tester.tap(othersHeader);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final paternal = find.text('نقطه‌ی اشتراک از طرف پدری');
      final mixed = find.text('نقطه‌ی اشتراک ترکیبی (پدری و مادری)');
      final maternal = find.text('نقطه‌ی اشتراک از طرف مادری');
      expect(paternal, findsWidgets);
      expect(mixed, findsOneWidget);
      expect(maternal, findsOneWidget);

      final yPat = tester.getTopLeft(paternal.last).dy;
      final yMix = tester.getTopLeft(mixed).dy;
      final yMat = tester.getTopLeft(maternal).dy;
      expect(yPat, lessThan(yMix), reason: 'پدری قبل از ترکیبی');
      expect(yMix, lessThan(yMat), reason: 'ترکیبی قبل از مادری');
    });
  });
}
