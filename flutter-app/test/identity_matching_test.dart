import 'package:bagzadeh_baneh/data.dart';
import 'package:bagzadeh_baneh/engine.dart';
import 'package:bagzadeh_baneh/questions.dart';
import 'package:flutter_test/flutter_test.dart';

Person _person({
  required String id,
  required String name,
  String given = '',
  String nickname = '',
}) =>
    Person(
      id: id,
      name: name,
      given: given,
      surnameNow: '',
      surnameAtBirth: '',
      nickname: nickname,
      gender: 'Male',
      deceased: false,
      fatherId: '',
      motherId: '',
      partnerId: '',
      partnerName: '',
      birthYear: '',
      birthPlace: '',
      bio: '',
      mobile: '',
      address: '',
      profession: '',
    );

void main() {
  group('space/ZWNJ-insensitive strict identity matching', () {
    test('normKey ignores spaces and ZWNJ', () {
      expect(normKey('محمد کریم'), normKey('محمدکریم'));
      expect(normKey('محمد\u200Cکریم'), normKey('محمد کریم'));
    });

    test('joined and spaced forms match strictly both ways', () {
      expect(scoreMatchStrict('محمدکریم', 'محمد کریم'), 1.0);
      expect(scoreMatchStrict('محمد کریم', 'محمدکریم'), 1.0);
      expect(scoreMatchStrict('محمد\u200Cکریم', 'محمد کریم'), 1.0);
      expect(matchAnswerStrict('محمدکریم', ['محمد کریم']), isTrue);
    });

    test('two-word given name inside full name matches spaceless answer', () {
      final father = _person(id: 'f1', name: 'محمد کریم احمدی');
      expect(candsOf(father), contains('محمد کریم'));
      expect(matchAnswerStrict('محمدکریم', candsOf(father)), isTrue);
      expect(matchAnswerStrict('محمد کریم', candsOf(father)), isTrue);
    });

    test('titled full name still matches spaceless two-word answer', () {
      final father = _person(id: 'f2', name: 'حاج محمد کریم احمدی');
      expect(matchAnswerStrict('محمدکریم', candsOf(father)), isTrue);
    });

    test('different names still rejected', () {
      expect(scoreMatchStrict('علی کریم', 'محمد کریم'), lessThan(0.95));
      expect(matchAnswerStrict('علی', ['محمد کریم']), isFalse);
    });

    test('first-name strict: spaceless two-word given matches, near-names do not',
        () {
      final p = _person(id: 'p1', name: 'محمد کریم احمدی', given: 'محمد کریم');
      expect(matchFirstNameStrict('محمدکریم', p), isTrue);
      expect(matchFirstNameStrict('محمد کریم', p), isTrue);
      final q = _person(id: 'p2', name: 'روژینا احمدی', given: 'روژینا');
      expect(matchFirstNameStrict('روژین', q), isFalse);
      expect(matchFirstNameStrict('روژینا', q), isTrue);
    });
  });
}
