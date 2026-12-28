import 'dart:math';

import 'package:bagzadeh_baneh/net_resilience.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pickProbeWinner', () {
    const order = ['a.example', 'b.example', 'c.example'];

    test('fastest healthy host wins', () {
      expect(
        pickProbeWinner({'a.example': 900, 'b.example': 200, 'c.example': 700}, order),
        'b.example',
      );
    });

    test('within 250ms the earlier host in preference order wins', () {
      expect(
        pickProbeWinner({'a.example': 400, 'b.example': 200}, order),
        'a.example',
      );
      expect(
        pickProbeWinner({'a.example': 451, 'b.example': 200}, order),
        'b.example',
      );
    });

    test('only later host healthy', () {
      expect(pickProbeWinner({'c.example': 300}, order), 'c.example');
    });

    test('no healthy host -> null', () {
      expect(pickProbeWinner(const {}, order), isNull);
    });
  });

  group('reconnectBackoff', () {
    test('exponential base with bounded jitter and 60s cap', () {
      final r = Random(7);
      int ms(int attempt) => reconnectBackoff(attempt, random: r).inMilliseconds;
      expect(ms(0), inInclusiveRange(2000, 2999));
      expect(ms(1), inInclusiveRange(4000, 4999));
      expect(ms(2), inInclusiveRange(8000, 8999));
      expect(ms(3), inInclusiveRange(16000, 16999));
      expect(ms(4), inInclusiveRange(32000, 32999));
      expect(ms(5), inInclusiveRange(60000, 60999));
      expect(ms(12), inInclusiveRange(60000, 60999));
    });

    test('negative attempt behaves like first attempt', () {
      final r = Random(3);
      final v = reconnectBackoff(-4, random: r).inMilliseconds;
      expect(v, inInclusiveRange(2000, 2999));
    });
  });
}
