import 'dart:math';
import 'contacts.dart';
import 'data.dart';
import 'engine.dart';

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
  final phoneQs = <QuizItem>[];

  void addPersonQ(List<QuizItem> list, String q, Person? x,
      {bool female = false}) {
    if (x == null || !usableName(x)) return;
    list.add(QuizItem(q, candsOf(x), female ? 'qF' : 'q'));
  }

  void addMultiQ(List<QuizItem> list, String q, List<Person> xs,
      {bool female = false}) {
    final names = <String>[];
    for (final x in xs) {
      if (!usableName(x)) continue;
      for (final c in candsOf(x)) {
        if (!names.contains(c)) names.add(c);
      }
    }
    if (names.isNotEmpty) {
      list.add(QuizItem(q, names, female ? 'qF' : 'q'));
    }
  }

  void addPhoneCandidate(Person? rel, String label) {
    if (rel == null) return;
    final raw = ContactBook.mobOf(rel.id, rel.mobile).trim();
    final digits = normalizeDigitsOnly(raw);
    if (digits.length < 10) return;
    final last4 = digits.substring(digits.length - 4);
    // difficulty='qP' signals strict phone matcher (full number OR last 4 digits)
    phoneQs.add(QuizItem(
      'شماره موبایل $label (${rel.displayName}) چیست؟ (کامل یا ۴ رقم آخر)',
      [digits, last4],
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

  if (!exclude.contains('father')) {
    addPersonQ(first, 'نام پدر شما چیست؟', father);
  }
  if (!exclude.contains('mother')) {
    addPersonQ(first, 'نام مادر شما چیست؟', mother, female: true);
  }
  if (!exclude.contains('spouse')) {
    if (spouses.isNotEmpty) {
      addMultiQ(first, 'نام همسر خود را بنویسید.', spouses,
          female: p.gender != 'Female');
    } else if (p.partnerName.isNotEmpty) {
      first.add(QuizItem('نام همسر شما چیست؟', [p.partnerName], 'q'));
    }
  }
  if (!exclude.contains('child') && kids.isNotEmpty) {
    addMultiQ(first, 'نام یکی از فرزندان خود را بنویسید.', kids);
  }
  if (!exclude.contains('sibling')) {
    if (sibs.isNotEmpty) {
      final brothers = sibs.where((x) => x.gender != 'Female').toList();
      final sisters = sibs.where((x) => x.gender == 'Female').toList();
      if (brothers.isNotEmpty) {
        addMultiQ(first, 'نام یکی از برادران خود را بنویسید.', brothers);
      }
      if (sisters.isNotEmpty) {
        addMultiQ(first, 'نام یکی از خواهران خود را بنویسید.', sisters,
            female: true);
      }
    }
    final daughters = kids.where((x) => x.gender == 'Female').toList();
    if (daughters.isNotEmpty) {
      addMultiQ(first, 'نام یکی از دختران خود را بنویسید.', daughters,
          female: true);
    }
  }

  // سوالات سخت‌تر: مادربزرگ پدری و مادری، دخترعمو/عمه‌زاده، دخترخاله/دایی‌زاده، سال تولد
  if (father != null) {
    final pgm = father.motherId.isNotEmpty ? data.byId(father.motherId) : null;
    addPersonQ(hard, 'نام مادربزرگ پدری شما چیست؟', pgm, female: true);
    if (!exclude.contains('uncle')) {
      final uncles = data
          .siblingsIds(father.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((x) => usableName(x) && x.gender == 'Male')
          .toList();
      if (uncles.isNotEmpty) {
        addMultiQ(paternal, 'نام یکی از عموهای خود را بنویسید.', uncles);
      }
      final aunts = data
          .siblingsIds(father.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((x) => usableName(x) && x.gender == 'Female')
          .toList();
      if (aunts.isNotEmpty) {
        addMultiQ(paternal, 'نام یکی از عمه‌های خود را بنویسید.', aunts,
            female: true);
      }
    }
    if (!exclude.contains('gf')) {
      final gf = father.fatherId.isNotEmpty ? data.byId(father.fatherId) : null;
      addPersonQ(paternal, 'نام پدربزرگ پدری شما چیست؟', gf);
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
      addMultiQ(hard, 'نام یکی از دخترعمو یا عمه‌زاده‌های خود را بنویسید.',
          patCousins,
          female: true);
    }
  }

  if (mother != null) {
    final mgm = mother.motherId.isNotEmpty ? data.byId(mother.motherId) : null;
    addPersonQ(hard, 'نام مادربزرگ مادری شما چیست؟', mgm, female: true);
    if (!exclude.contains('muncle')) {
      final uncles = data
          .siblingsIds(mother.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((x) => usableName(x) && x.gender == 'Male')
          .toList();
      if (uncles.isNotEmpty) {
        addMultiQ(maternal, 'نام یکی از دایی‌های خود را بنویسید.', uncles);
      }
    }
    if (!exclude.contains('mgf')) {
      final mgf = mother.fatherId.isNotEmpty ? data.byId(mother.fatherId) : null;
      addPersonQ(maternal, 'نام پدربزرگ مادری شما چیست؟', mgf);
    }
    if (!exclude.contains('aunt')) {
      final aunts = data
          .siblingsIds(mother.id)
          .map((e) => data.byId(e))
          .whereType<Person>()
          .where((x) => usableName(x) && x.gender == 'Female')
          .toList();
      if (aunts.isNotEmpty) {
        addMultiQ(maternal, 'نام یکی از خاله‌های خود را بنویسید.', aunts,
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
      addMultiQ(hard, 'نام یکی از دخترخاله یا دایی‌زاده‌های خود را بنویسید.',
          matCousins,
          female: true);
    }
  }

  // سوال سال تولد (اگر ثبت شده باشد)
  final by = normalizeDigitsOnly(p.birthYear);
  if (by.length == 4) {
    hard.add(QuizItem('سال تولد شما چند است؟', [by], 'qN'));
  }

  // جمع‌آوری سوال‌های شماره موبایل اطرافیان نزدیک (امنیت بسیار بالاتر در برابر افراد غریبه)
  addPhoneCandidate(p, 'خودتان');
  addPhoneCandidate(father, 'پدر');
  addPhoneCandidate(mother, 'مادر');
  for (final sp in spouses) {
    addPhoneCandidate(sp, 'همسر');
  }
  for (final b in sibs) {
    addPhoneCandidate(b, b.gender == 'Female' ? 'خواهر' : 'برادر');
  }
  for (final k in kids) {
    addPhoneCandidate(k, k.gender == 'Female' ? 'دختر' : 'پسر');
  }
  if (father != null) {
    for (final u in data
        .siblingsIds(father.id)
        .map(data.byId)
        .whereType<Person>()) {
      addPhoneCandidate(u, u.gender == 'Female' ? 'عمه' : 'عمو');
    }
  }

  final picked = <QuizItem>[];
  void takeOne(List<QuizItem> list) {
    if (list.isNotEmpty) {
      picked.add(list.removeAt(rnd.nextInt(list.length)));
    }
  }

  // ۱) اجباری: یک سوال شماره موبایل از اطرافیان نزدیک (در صورت وجود)
  takeOne(phoneQs);

  // ۲) اجباری: حداقل یک سوال سخت‌تر (مادربزرگ‌ها / دخترعمو / دخترخاله / سال تولد)
  takeOne(hard);

  // ۳) اجباری: حداقل یک سوال از بستگان زن
  final all = <QuizItem>[...hard, ...first, ...paternal, ...maternal];
  final femaleQs = all.where((q) => q.difficulty == 'qF').toList();
  if (femaleQs.isNotEmpty && !picked.any((q) => q.difficulty == 'qF')) {
    final f = femaleQs[rnd.nextInt(femaleQs.length)];
    picked.add(f);
    hard.removeWhere((e) => identical(e, f));
    first.removeWhere((e) => identical(e, f));
    paternal.removeWhere((e) => identical(e, f));
    maternal.removeWhere((e) => identical(e, f));
  }

  takeOne(first);
  takeOne(paternal);
  takeOne(maternal);
  final rest = [...hard, ...first, ...paternal, ...maternal];
  final restF = rest.where((q) => q.difficulty == 'qF').toList();
  final restM = rest.where((q) => q.difficulty != 'qF').toList();
  while (picked.length < 6 && (restF.isNotEmpty || restM.isNotEmpty)) {
    final nF = picked.where((q) => q.difficulty == 'qF').length;
    if (restF.isNotEmpty && (nF < 3 || restM.isEmpty)) {
      picked.add(restF.removeAt(rnd.nextInt(restF.length)));
    } else if (restM.isNotEmpty) {
      picked.add(restM.removeAt(rnd.nextInt(restM.length)));
    } else {
      picked.add(restF.removeAt(rnd.nextInt(restF.length)));
    }
  }
  return picked;
}
