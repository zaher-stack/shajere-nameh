import 'dart:math';
import 'data.dart';
import 'engine.dart';

List<String> candsOf(Person x) {
  final out = <String>[];
  for (final v in [x.name, x.given, x.nickname]) {
    if (v.isNotEmpty && !out.contains(v)) out.add(v);
  }
  for (final a in extractAliases(x.name)) {
    if (!out.contains(a)) out.add(a);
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

  final father = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
  final mother = p.motherId.isNotEmpty ? data.byId(p.motherId) : null;
  if (!exclude.contains('father')) {
    addPersonQ(first, 'نام پدر شما چیست؟', father);
  }
  if (!exclude.contains('mother')) {
    addPersonQ(first, 'نام مادر شما چیست؟', mother, female: true);
  }
  if (!exclude.contains('spouse') && p.partnerName.isNotEmpty) {
    first.add(QuizItem('نام همسر شما چیست؟', [p.partnerName], 'q'));
  }
  final kids = data
      .childrenIds(p.id)
      .map((e) => data.byId(e))
      .whereType<Person>()
      .where(usableName)
      .toList();
  if (!exclude.contains('child')) {
    if (kids.isNotEmpty) {
      addMultiQ(first, 'نام یکی از فرزندان خود را بنویسید.', kids);
    }
  }
  if (!exclude.contains('sibling')) {
    final sibs = data
        .siblingsIds(p.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .where(usableName)
        .toList();
    if (sibs.isNotEmpty) {
      addMultiQ(first, 'نام یکی از برادران یا خواهران خود را بنویسید.', sibs);
      final sisters =
          sibs.where((x) => x.gender == 'Female').toList();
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
    // دخترعمو/عمه‌زاده و دخترخاله/دایی‌زاده (امنیت بیشتر: نام‌های زنانه)
    final fSibs = data
        .siblingsIds(p.fatherId)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .toList();
    final mSibs = data
        .siblingsIds(p.motherId)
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
    final matCousins = <Person>[];
    for (final s in mSibs) {
      for (final c in data.childrenIds(s.id)) {
        final x = data.byId(c);
        if (x != null && x.gender == 'Female') matCousins.add(x);
      }
    }
    if (patCousins.isNotEmpty) {
      addMultiQ(first, 'نام یکی از دخترعمو یا عمه‌زاده‌های خود را بنویسید.',
          patCousins,
          female: true);
    }
    if (matCousins.isNotEmpty) {
      addMultiQ(first, 'نام یکی از دخترخاله یا دایی‌زاده‌های خود را بنویسید.',
          matCousins,
          female: true);
    }
  }

  if (father != null) {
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
  }

  if (mother != null) {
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
  }

  final picked = <QuizItem>[];
  void takeOne(List<QuizItem> list) {
    if (list.isNotEmpty) {
      picked.add(list.removeAt(rnd.nextInt(list.length)));
    }
  }

  // اجباری: حداقل یک سوال از بستگان زن (امنیت بیشتر)
  final all = <QuizItem>[...first, ...paternal, ...maternal];
  final femaleQs = all.where((q) => q.difficulty == 'qF').toList();
  if (femaleQs.isNotEmpty) {
    final f = femaleQs[rnd.nextInt(femaleQs.length)];
    picked.add(f);
    first.removeWhere((e) => identical(e, f));
    paternal.removeWhere((e) => identical(e, f));
    maternal.removeWhere((e) => identical(e, f));
  }
  takeOne(first);
  takeOne(paternal);
  takeOne(maternal);
  final rest = [...first, ...paternal, ...maternal];
  // اولویت با سوال‌های زنانه (نام خانم‌ها در شجره‌ی عمومی نیست = امنیت بیشتر)
  final restF = rest.where((q) => q.difficulty == 'qF').toList();
  final restM = rest.where((q) => q.difficulty != 'qF').toList();
  while (picked.length < 6 && (restF.isNotEmpty || restM.isNotEmpty)) {
    final nF = picked.where((q) => q.difficulty == 'qF').length;
    if (restF.isNotEmpty && (nF < 4 || restM.isEmpty)) {
      picked.add(restF.removeAt(rnd.nextInt(restF.length)));
    } else if (restM.isNotEmpty) {
      picked.add(restM.removeAt(rnd.nextInt(restM.length)));
    } else {
      picked.add(restF.removeAt(rnd.nextInt(restF.length)));
    }
  }
  return picked;
}
