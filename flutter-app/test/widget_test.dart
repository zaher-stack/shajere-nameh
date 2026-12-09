import 'package:flutter_test/flutter_test.dart';
import 'package:bagzadeh_baneh/engine.dart';

void main() {
  test('matchAnswer handles spacing and abbreviations', () {
    expect(matchAnswer('محمد امین', ['محمدامین']), true);
    expect(matchAnswer('صالح', ['محمد صالح بگ']), true);
    expect(matchAnswer('محمد بگ', ['حاج محمد بگ']), true);
    expect(matchAnswer('احمد بگ', ['محمد بگ دارینه']), false);
    expect(matchAnswer('حسین', ['حسن بگ']), false);
    expect(matchAnswer('رضا احمدي', ['رضا احمدی']), true);
  });
}
