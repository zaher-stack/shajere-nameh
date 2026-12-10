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

  void addPersonQ(List<QuizItem> list, String q, Person? x) {
    if (x == null || !usableName(x)) return;
    list.add(QuizItem(q, candsOf(x), 'q'));
  }

  void addMultiQ(List<QuizItem> list, String q, List<Person> xs) {
    final names = <String>[];
    for (final x in xs) {
      if (!usableName(x)) continue;
      for (final c in candsOf(x)) {
        if (!names.contains(c)) names.add(c);
      }
    }
    if (names.isNotEmpty) list.add(QuizItem(q, names, 'q'));
  }

  final father = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
  final mother = p.motherId.isNotEmpty ? data.byId(p.motherId) : null;
  if (!exclude.contains('father')) {
    addPersonQ(first, 'نام پدر شما چیست؟', father);
  }
  if (!exclude.contains('mother')) {
    addPersonQ(first, 'نام مادر شما چیست؟', mother);
  }
  if (!exclude.contains('spouse') && p.partnerName.isNotEmpty) {
    first.add(QuizItem('نام همسر شما چیست؟', [p.partnerName], 'q'));
  }
  if (!exclude.contains('child')) {
    final kids = data
        .childrenIds(p.id)
        .map((e) => data.byId(e))
        .whereType<Person>()
        .where(usableName)
        .toList();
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
        addMultiQ(paternal, 'نام یکی از عمه‌های خود را بنویسید.', aunts);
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
        addMultiQ(maternal, 'نام یکی از خاله‌های خود را بنویسید.', aunts);
      }
    }
  }

  final picked = <QuizItem>[];
  if (first.isNotEmpty) picked.add(first.removeAt(rnd.nextInt(first.length)));
  if (paternal.isNotEmpty) {
    picked.add(paternal.removeAt(rnd.nextInt(paternal.length)));
  }
  if (maternal.isNotEmpty) {
    picked.add(maternal.removeAt(rnd.nextInt(maternal.length)));
  }
  final rest = [...first, ...paternal, ...maternal];
  while (picked.length < 3 && rest.isNotEmpty) {
    picked.add(rest.removeAt(rnd.nextInt(rest.length)));
  }
  return picked;
}
