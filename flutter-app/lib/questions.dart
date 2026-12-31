import 'dart:math';
import 'contacts.dart';
import 'data.dart';
import 'engine.dart';
import 'i18n.dart';

/// نرمال‌سازی ارقام فارسی/عربی/انگلیسی برای مقایسهٔ شماره موبایل و سال تولد
String normalizeDigitsOnly(String raw) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final sb = StringBuffer();
  for (final ch in raw.runes) {
    final c = String.fromCharCode(ch);
    final fi = fa.indexOf(c);
    if (fi >= 0) {
      sb.write(fi);
      continue;
    }
    final ai = ar.indexOf(c);
    if (ai >= 0) {
      sb.write(ai);
      continue;
    }
    if (c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57) {
      sb.write(c);
    }
  }
  var s = sb.toString();
  if (s.startsWith('0098') && s.length >= 12) s = '0${s.substring(4)}';
  if (s.startsWith('98') && s.length >= 11) s = '0${s.substring(2)}';
  if (s.length == 10 && s.startsWith('9')) s = '0$s';
  return s;
}

bool matchPhoneOrLast4(String userInput, String storedPhone) {
  final u = normalizeDigitsOnly(userInput);
  final s = normalizeDigitsOnly(storedPhone);
  if (u.isEmpty || s.length < 7) return false;
  if (u == s) return true;
  if (u.length == 4 && s.endsWith(u)) return true;
  return false;
}

/// تبدیل ارقام لاتین به فارسی (برای نمایش سال در متن سؤال)
String _toFaDigits(String s) => localizeDigits(s);

/// برچسب دوتقویمی سال تولد: «۱۳۷۰ شمسی (۱۹۹۱ میلادی)» یا برعکس — تا کاربر
/// سال را به هر تقویمی که می‌شناسد پیدا کند.
String birthYearFaLabel(int y) {
  if (currentCalendar == AppCalendar.gregorian) {
    if (y >= 1100 && y <= 1600) return _toFaDigits('${y + 621}');
    return _toFaDigits('$y');
  }
  if (y >= 1700 && y <= 2200) {
    return trf('{0} میلادی ({1} شمسی)', [_toFaDigits('$y'), _toFaDigits('${y - 621}')]);
  }
  if (y >= 1100 && y <= 1600) {
    return trf('{0} شمسی ({1} میلادی)', [_toFaDigits('$y'), _toFaDigits('${y + 621}')]);
  }
  return _toFaDigits('$y');
}

/// پذیرش پاسخ سال تولد در هر دو تقویم شمسی و میلادی و حالت عامیانهٔ دو رقمی
/// شمسی (مثل «۷۰» به‌جای ۱۳۷۰). تبدیل شمسی/میلادی با هر دو اختلاف ۶۲۱ و ۶۲۲
/// پذیرفته می‌شود چون مرز سال دو تقویم دقیقاً روی هم نمی‌افتد.
bool birthYearAccepts(String input, String stored) {
  final normIn = normalizeDigitsOnly(input);
  final normSt = normalizeDigitsOnly(stored);
  final a = int.tryParse(normIn);
  final st = int.tryParse(normSt);
  if (a == null || st == null) return normIn == normSt;
  if (a == st) return true;
  final sIsShamsi = st >= 1100 && st <= 1600;
  final sIsGreg = st >= 1700 && st <= 2200;
  if (sIsShamsi && (a == st + 621 || a == st + 622)) return true;
  if (sIsGreg && (a == st - 621 || a == st - 622)) return true;
  if (a < 100) {
    if (sIsShamsi && a == st % 100) return true;
    if (sIsGreg &&
        (a == st % 100 || a == (st - 621) % 100 || a == (st - 622) % 100)) {
      return true;
    }
  }
  return false;
}

List<String> candsOf(Person x) {
  final out = <String>[];
  for (final v in [x.name, x.given, x.nickname]) {
    if (v.isNotEmpty && !out.contains(v)) out.add(v);
  }
  for (final a in extractAliases(x.name)) {
    if (!out.contains(a)) out.add(a);
  }
  // نام دوکلمه‌ای آغازین/پایانی (مثلاً «محمد کریم» از «محمد کریم احمدی») هم
  // پاسخ معتبر است تا تفاوت فاصله/نیم‌فاصله («محمدکریم») خطای جعلی ندهد.
  final toks = strippedTokens(x.name);
  if (toks.length >= 3) {
    final first2 = toks.sublist(0, 2).join(' ');
    if (!out.contains(first2)) out.add(first2);
    final last2 = toks.sublist(toks.length - 2).join(' ');
    if (!out.contains(last2)) out.add(last2);
  }
  return out;
}

List<QuizItem> buildIdentityQuestions(Person p,
    {Set<String> exclude = const {}}) {
  final data = AppData.instance;
  final rnd = Random.secure();
  final first = <QuizItem>[];
  final paternal = <QuizItem>[];
  final maternal = <QuizItem>[];
  final hard = <QuizItem>[];
  final phoneFemale = <QuizItem>[];
  final phoneOther = <QuizItem>[];
  final inlaws = <QuizItem>[];
  final grandDaughterKids = <QuizItem>[];
  final grandSonKids = <QuizItem>[];

  void addPersonQ(List<QuizItem> list, String q, Person? x,
      {bool female = false, bool male = false}) {
    if (x == null || !usableName(x)) return;
    list.add(QuizItem(q, candsOf(x), female ? 'qF' : (male ? 'qM' : 'q')));
  }

  void addMultiQ(List<QuizItem> list, String q, List<Person> xs,
      {bool female = false, bool male = false}) {
    final names = <String>[];
    for (final x in xs) {
      if (!usableName(x)) continue;
      for (final c in candsOf(x)) {
        if (!names.contains(c)) names.add(c);
      }
    }
    if (names.isNotEmpty) {
      list.add(QuizItem(q, names, female ? 'qF' : (male ? 'qM' : 'q')));
    }
  }

  // سؤال شماره موبایل گروهی: نام هیچ‌کس داخل متن سؤال نیست (وگرنه پاسخ سؤال
  // بعدی لو می‌رفت) و شمارهٔ هر یک از اعضای گروه پاسخ درست است تا سؤال
  // مبهم نشود. difficulty='qP' یعنی تطبیق شمارهٔ کامل یا ۴ رقم آخر.
  void addPhoneGroup(
      List<QuizItem> pool, String label, Iterable<Person?> persons) {
    final answers = <String>[];
    for (final rel in persons) {
      if (rel == null) continue;
      final raw = ContactBook.mobOf(rel.id, rel.mobile).trim();
      final digits = normalizeDigitsOnly(raw);
      if (digits.length < 10) continue;
      final last4 = digits.substring(digits.length - 4);
      if (!answers.contains(digits)) answers.add(digits);
      if (!answers.contains(last4)) answers.add(last4);
    }
    if (answers.isEmpty) return;
    pool.add(QuizItem(
      trf('شماره موبایل {0} چیست؟ (کامل یا ۴ رقم آخر)', [label]),
      answers,
      'qP',
    ));
  }

  final father = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
  final mother = p.motherId.isNotEmpty ? data.byId(p.motherId) : null;
  final spouses = data.spousesOf(p.id);
  final kids = data
      .childrenIds(p.id)
      .map((e) => data.byId(e))
      .whereType<Person>()
      .where(usableName)
      .toList();
  final sibs = data
      .siblingsIds(p.id)
      .map((e) => data.byId(e))
      .whereType<Person>()
      .where(usableName)
      .toList();

  // بستگان همسر (پدر/مادر و خواهر/برادر همسر) و نوه‌ها و عروس/دامادها —
  // اطلاعاتی که معمولاً در شرح‌حال‌های عمومی (مثل کانال تلگرام) نیست و
  // دانستنش فقط از نزدیکان خانواده برمی‌آید.
  final inlawRelatives = <Person>[];
  for (final sp in spouses) {
    final spFather = sp.fatherId.isNotEmpty ? data.byId(sp.fatherId) : null;
    final spMother = sp.motherId.isNotEmpty ? data.byId(sp.motherId) : null;
    addPersonQ(inlaws, tr('نام پدر همسرتان چیست؟'), spFather, male: true);
    addPersonQ(inlaws, tr('نام مادر همسرتان چیست؟'), spMother, female: true);
    final spSibs = data
        .siblingsIds(sp.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .where(usableName)
        .toList();
    addMultiQ(inlaws, tr('نام یکی از برادران همسرتان را بنویسید.'),
        spSibs.where((x) => x.gender != 'Female').toList(),
        male: true);
    addMultiQ(inlaws, tr('نام یکی از خواهران همسرتان را بنویسید.'),
        spSibs.where((x) => x.gender == 'Female').toList(),
        female: true);
    if (spFather != null) inlawRelatives.add(spFather);
    if (spMother != null) inlawRelatives.add(spMother);
    inlawRelatives.addAll(spSibs);
  }
  final grandViaDaughters = <Person>[];
  final grandViaSons = <Person>[];
  for (final k in kids) {
    final gk = data
        .childrenIds(k.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .where(usableName)
        .toList();
    if (k.gender == 'Female') {
      grandViaDaughters.addAll(gk);
    } else {
      grandViaSons.addAll(gk);
    }
  }
  if (grandViaDaughters.isNotEmpty) {
    final grandDaughters =
        grandViaDaughters.where((x) => x.gender == 'Female').toList();
    if (grandDaughters.isNotEmpty) {
      addMultiQ(grandDaughterKids,
          tr('نام یکی از نوه‌های دختری خود را بنویسید.'), grandDaughters,
          female: true);
    }
    addMultiQ(grandDaughterKids,
        tr('نام یکی از فرزندان دخترتان (نوهٔ دختری) را بنویسید.'), grandViaDaughters);
  }
  if (grandViaSons.isNotEmpty) {
    addMultiQ(grandSonKids, tr('نام یکی از نوه‌های پسری خود را بنویسید.'),
        grandViaSons, male: true);
  }
  final daughtersInLaw = <Person>[];
  final sonsInLaw = <Person>[];
  for (final k in kids) {
    for (final sp in data.spousesOf(k.id)) {
      if (!usableName(sp)) continue;
      if (k.gender != 'Female') {
        daughtersInLaw.add(sp);
      } else {
        sonsInLaw.add(sp);
      }
    }
  }
  if (daughtersInLaw.isNotEmpty) {
    addMultiQ(inlaws, tr('نام یکی از عروس‌های خود را بنویسید.'), daughtersInLaw,
        female: true);
  }
  if (sonsInLaw.isNotEmpty) {
    addMultiQ(inlaws, tr('نام یکی از دامادهای خود را بنویسید.'), sonsInLaw,
        male: true);
  }

  if (!exclude.contains('father')) {
    addPersonQ(first, tr('نام پدر شما چیست؟'), father, male: true);
  }
  if (!exclude.contains('mother')) {
    addPersonQ(first, tr('نام مادر شما چیست؟'), mother, female: true);
  }
  if (!exclude.contains('spouse')) {
    if (spouses.isNotEmpty) {
      addMultiQ(first, tr('نام همسر خود را بنویسید.'), spouses,
          female: p.gender != 'Female', male: p.gender == 'Female');
    } else if (p.partnerName.isNotEmpty) {
      first.add(QuizItem(tr('نام همسر شما چیست؟'), [p.partnerName], 'q'));
    }
  }
  if (!exclude.contains('child') && kids.isNotEmpty) {
    addMultiQ(first, tr('نام یکی از فرزندان خود را بنویسید.'), kids);
  }
  if (!exclude.contains('sibling')) {
    if (sibs.isNotEmpty) {
      final brothers = sibs.where((x) => x.gender != 'Female').toList();
      final sisters = sibs.where((x) => x.gender == 'Female').toList();
      if (brothers.isNotEmpty) {
        addMultiQ(first, tr('نام یکی از برادران خود را بنویسید.'), brothers,
            male: true);
      }
      if (sisters.isNotEmpty) {
        addMultiQ(first, tr('نام یکی از خواهران خود را بنویسید.'), sisters,
            female: true);
      }
    }
    final daughters = kids.where((x) => x.gender == 'Female').toList();
    if (daughters.isNotEmpty) {
      addMultiQ(first, tr('نام یکی از دختران خود را بنویسید.'), daughters,
          female: true);
    }
  }

  // سوالات سخت‌تر: مادربزرگ پدری و مادری، دخترعمو/عمه‌زاده، دخترخاله/دایی‌زاده، سال تولد
  if (father != null) {
    final pgm = father.motherId.isNotEmpty ? data.byId(father.motherId) : null;
    addPersonQ(hard, tr('نام مادربزرگ پدری شما چیست؟'), pgm, female: true);
    if (!exclude.contains('uncle')) {
      final uncles = data
          .siblingsIds(father.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((x) => usableName(x) && x.gender == 'Male')
          .toList();
      if (uncles.isNotEmpty) {
        addMultiQ(paternal, tr('نام یکی از عموهای خود را بنویسید.'), uncles,
            male: true);
      }
      final aunts = data
          .siblingsIds(father.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((x) => usableName(x) && x.gender == 'Female')
          .toList();
      if (aunts.isNotEmpty) {
        addMultiQ(paternal, tr('نام یکی از عمه‌های خود را بنویسید.'), aunts,
            female: true);
      }
    }
    if (!exclude.contains('gf')) {
      final gf = father.fatherId.isNotEmpty ? data.byId(father.fatherId) : null;
      addPersonQ(paternal, tr('نام پدربزرگ پدری شما چیست؟'), gf, male: true);
    }
    final fSibs = data
        .siblingsIds(father.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .toList();
    final patCousins = <Person>[];
    for (final s in fSibs) {
      for (final c in data.childrenIds(s.id)) {
        final x = data.byId(c);
        if (x != null && x.gender == 'Female') patCousins.add(x);
      }
    }
    if (patCousins.isNotEmpty) {
      addMultiQ(hard, tr('نام یکی از دخترعمو یا عمه‌زاده‌های خود را بنویسید.'),
          patCousins,
          female: true);
    }
  }

  if (mother != null) {
    final mgm = mother.motherId.isNotEmpty ? data.byId(mother.motherId) : null;
    addPersonQ(hard, tr('نام مادربزرگ مادری شما چیست؟'), mgm, female: true);
    if (!exclude.contains('muncle')) {
      final uncles = data
          .siblingsIds(mother.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((x) => usableName(x) && x.gender == 'Male')
          .toList();
      if (uncles.isNotEmpty) {
        addMultiQ(maternal, tr('نام یکی از دایی‌های خود را بنویسید.'), uncles,
            male: true);
      }
    }
    if (!exclude.contains('mgf')) {
      final mgf = mother.fatherId.isNotEmpty ? data.byId(mother.fatherId) : null;
      addPersonQ(maternal, tr('نام پدربزرگ مادری شما چیست؟'), mgf, male: true);
    }
    if (!exclude.contains('aunt')) {
      final aunts = data
          .siblingsIds(mother.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((x) => usableName(x) && x.gender == 'Female')
          .toList();
      if (aunts.isNotEmpty) {
        addMultiQ(maternal, tr('نام یکی از خاله‌های خود را بنویسید.'), aunts,
            female: true);
      }
    }
    final mSibs = data
        .siblingsIds(mother.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .toList();
    final matCousins = <Person>[];
    for (final s in mSibs) {
      for (final c in data.childrenIds(s.id)) {
        final x = data.byId(c);
        if (x != null && x.gender == 'Female') matCousins.add(x);
      }
    }
    if (matCousins.isNotEmpty) {
      addMultiQ(hard, tr('نام یکی از دخترخاله یا دایی‌زاده‌های خود را بنویسید.'),
          matCousins,
          female: true);
    }
  }

  // سوال سال تولد (اگر ثبت شده باشد)
  final by = normalizeDigitsOnly(p.birthYear);
  if (by.length == 4) {
    hard.add(QuizItem(tr('سال تولد شما چند است؟ (شمسی یا میلادی)'), [by], 'qN'));
  }

  // سال تولد بستگان نزدیک و نام فرزند با سال تولد مشخص (پاسخ‌های دقیق و کم‌حدس)
  void addBirthYearQ(String q, Person? x) {
    if (x == null) return;
    final y = normalizeDigitsOnly(x.birthYear);
    if (y.length == 4) {
      hard.add(QuizItem(trf('{0} (شمسی یا میلادی)', [q]), [y], 'qN'));
    }
  }

  addBirthYearQ(tr('سال تولد پدر شما چند است؟'), father);
  addBirthYearQ(tr('سال تولد مادر شما چند است؟'), mother);
  for (final sp in spouses) {
    addBirthYearQ(tr('سال تولد همسرتان چند است؟'), sp);
  }
  final kidsByYear = <String, List<Person>>{};
  for (final k in kids) {
    final y = normalizeDigitsOnly(k.birthYear);
    if (y.length == 4) kidsByYear.putIfAbsent(y, () => []).add(k);
  }
  kidsByYear.forEach((y, group) {
    final allFemale = group.every((x) => x.gender == 'Female');
    final allMale = group.every((x) => x.gender != 'Female');
    final yLabel = birthYearFaLabel(int.tryParse(y) ?? 0);
    final label = allFemale
        ? trf('نام دخترتان که سال تولدش {0} است چیست؟', [yLabel])
        : allMale
            ? trf('نام پسرتان که سال تولدش {0} است چیست؟', [yLabel])
            : trf('نام فرزندتان که سال تولدش {0} است چیست؟', [yLabel]);
    addMultiQ(hard, label, group, female: allFemale, male: allMale);
  });

  // جمع‌آوری سؤال‌های شماره موبایل اطرافیان نزدیک — گروهی و بدون نام شخص در
  // متن سؤال (امنیت بسیار بالاتر در برابر افراد غریبه؛ بانوان در اولویت)
  final paternalSibs = father == null
      ? <Person>[]
      : data
          .siblingsIds(father.id)
          .map(data.byId)
          .whereType<Person>()
          .toList();
  final maternalSibs = mother == null
      ? <Person>[]
      : data
          .siblingsIds(mother.id)
          .map(data.byId)
          .whereType<Person>()
          .toList();
  addPhoneGroup(phoneFemale, tr('خودتان'), [p]);
  addPhoneGroup(phoneFemale, tr('مادرتان'), [mother]);
  addPhoneGroup(
      phoneFemale, tr('همسرتان'), spouses.where((x) => x.gender == 'Female'));
  addPhoneGroup(phoneFemale, tr('یکی از خواهرانتان'),
      sibs.where((x) => x.gender == 'Female'));
  addPhoneGroup(phoneFemale, tr('یکی از دخترانتان'),
      kids.where((x) => x.gender == 'Female'));
  addPhoneGroup(phoneFemale, tr('یکی از عمه‌هایتان'),
      paternalSibs.where((x) => x.gender == 'Female'));
  addPhoneGroup(phoneFemale, tr('یکی از خاله‌هایتان'),
      maternalSibs.where((x) => x.gender == 'Female'));
  addPhoneGroup(phoneFemale, tr('یکی از بستگان زن همسرتان'),
      inlawRelatives.where((x) => x.gender == 'Female'));
  addPhoneGroup(phoneOther, tr('پدرتان'), [father]);
  addPhoneGroup(
      phoneOther, tr('همسرتان'), spouses.where((x) => x.gender != 'Female'));
  addPhoneGroup(phoneOther, tr('یکی از برادرانتان'),
      sibs.where((x) => x.gender != 'Female'));
  addPhoneGroup(phoneOther, tr('یکی از پسرانتان'),
      kids.where((x) => x.gender != 'Female'));
  addPhoneGroup(phoneOther, tr('یکی از عموهایتان'),
      paternalSibs.where((x) => x.gender != 'Female'));
  addPhoneGroup(phoneOther, tr('یکی از دایی‌هایتان'),
      maternalSibs.where((x) => x.gender != 'Female'));
  addPhoneGroup(phoneOther, tr('یکی از بستگان مرد همسرتان'),
      inlawRelatives.where((x) => x.gender != 'Female'));

  final picked = <QuizItem>[];
  final pools = <List<QuizItem>>[
    first,
    paternal,
    maternal,
    hard,
    inlaws,
    grandDaughterKids,
    grandSonKids,
    phoneFemale,
    phoneOther,
  ];
  const targetCount = 10;
  int femalePicked() => picked.where((q) => q.difficulty == 'qF').length;
  void takeFrom(List<QuizItem> pool) {
    if (pool.isEmpty) return;
    picked.add(pool.removeAt(rnd.nextInt(pool.length)));
  }

  bool takeFemale() {
    final srcs = <List<QuizItem>>[
      first,
      paternal,
      maternal,
      hard,
      inlaws,
      grandDaughterKids
    ];
    final allF = <QuizItem>[
      for (final s in srcs) ...s.where((q) => q.difficulty == 'qF'),
    ];
    if (allF.isEmpty) return false;
    final f = allF[rnd.nextInt(allF.length)];
    for (final s in srcs) {
      s.remove(f);
    }
    picked.add(f);
    return true;
  }

  void takeWeightedWhere(bool Function(QuizItem) test) {
    var total = 0;
    final cand = <List<QuizItem>>[];
    for (final p in pools) {
      final f = p.where(test).toList();
      if (f.isNotEmpty) {
        cand.add(f);
        total += f.length;
      }
    }
    if (total == 0) return;
    var r = rnd.nextInt(total);
    for (final f in cand) {
      if (r < f.length) {
        final item = f[r];
        for (final p in pools) {
          p.remove(item);
        }
        picked.add(item);
        return;
      }
      r -= f.length;
    }
  }

  void takeWeighted() => takeWeightedWhere((_) => true);

  // ۱) دو سؤال شماره موبایل — اول بانوان نزدیک (مادر، همسر، خواهر، دختر،
  // عمه، خاله، بستگان زن همسر) و در نبودشان بقیهٔ بستگان
  takeFrom(phoneFemale);
  takeFrom(phoneFemale);
  if (picked.length < 2) {
    takeFrom(phoneOther);
    takeFrom(phoneOther);
  }
  // ۲) حداقل یک سؤال سخت (مادربزرگ‌ها، دخترعمو/خاله‌زاده‌ها، سال‌های تولد)
  takeFrom(hard);
  // ۳) حداقل یک سؤال از خانوادهٔ همسر و عروس/دامادها (در صورت وجود)
  takeFrom(inlaws);
  // ۴) حداقل یک سؤال از نوه‌ها — ترجیحاً دختری (در صورت وجود)
  takeFrom(grandDaughterKids);
  // ۵) دست‌کم پنج سؤال از بانوان خانواده (در صورت وجود در شجره)
  while (femalePicked() < 5 && takeFemale()) {}
  // ۶) یک شمارهٔ دیگر از بستگان (مثلاً پدر)
  if (picked.length < targetCount) takeFrom(phoneOther);
  // ۷) تکمیل تا ده سؤال: اول بدون سؤال‌های «نام مردان» (که در شرح‌حال عمومی
  // آمده)، بعد هرچه ماند؛ اگر شجره ناقص بود هرچه هست پرسیده می‌شود
  // (کفایت تعداد/بانوان بودن را identityQuestionsSufficient در صفحهٔ ورود می‌سنجد)
  while (picked.length < targetCount) {
    if (femalePicked() < 5 && takeFemale()) continue;
    final before = picked.length;
    takeWeightedWhere((q) => q.difficulty != 'qM');
    if (picked.length == before) takeWeighted();
    if (picked.length == before) break;
  }
  return picked;
}

/// حداقل تعداد سؤال برای اینکه احراز هویت «فقط با سؤال» کافی شمرده شود.
const int kMinIdentityQuestions = 8;
const int kMinFemaleIdentityQuestions = 3;

int femaleQuestionCount(List<QuizItem> qs) =>
    qs.where((q) => q.difficulty == 'qF').length;

/// اگر برای پروفایلی سؤال کافی ساخته نشود — به‌ویژه وقتی در شجره‌نامه
/// اطلاعات بانوان و بستگان نزدیک ثبت نشده — ورود با چند سؤال ساده نباید
/// عبور کند؛ صفحهٔ ورود در این حالت کاربر را به کد دعوت ارجاع می‌دهد.
bool identityQuestionsSufficient(List<QuizItem> qs) =>
    qs.length >= kMinIdentityQuestions &&
    femaleQuestionCount(qs) >= kMinFemaleIdentityQuestions;
