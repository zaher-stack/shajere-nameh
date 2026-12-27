import 'package:bagzadeh_baneh/session_cookie.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('session cookie value (uid:token)', () {
    test('format/parse round-trip', () {
      final v = formatSessionCookie('I9I3B', 'bgbs_abc-DEF_123');
      final p = parseSessionCookie(v);
      expect(p, isNotNull);
      expect(p!.uid, 'I9I3B');
      expect(p.token, 'bgbs_abc-DEF_123');
    });

    test('token containing colons keeps the remainder intact', () {
      final p = parseSessionCookie('U1:tok:with:colons');
      expect(p, isNotNull);
      expect(p!.uid, 'U1');
      expect(p.token, 'tok:with:colons');
    });

    test('invalid values parse to null', () {
      expect(parseSessionCookie(null), isNull);
      expect(parseSessionCookie(''), isNull);
      expect(parseSessionCookie('   '), isNull);
      expect(parseSessionCookie('nocolon'), isNull);
      expect(parseSessionCookie(':tok'), isNull);
      expect(parseSessionCookie('uid:'), isNull);
      expect(parseSessionCookie('uid:   '), isNull);
    });

    test('surrounding whitespace is trimmed', () {
      final p = parseSessionCookie('  U2 : tok2 ');
      expect(p, isNotNull);
      expect(p!.uid, 'U2');
      expect(p.token, 'tok2');
    });
  });
}
