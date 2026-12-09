class Jalali {
  final int jy, jm, jd;
  const Jalali(this.jy, this.jm, this.jd);

  static const monthNames = [
    'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور',
    'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند',
  ];
  static const weekNames = ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج'];

  static int _div(int a, int b) => (a / b).truncate();
  static int _mod(int a, int b) => a - (a / b).truncate() * b;

  static Map<String, int> _jalCal(int jy) {
    const breaks = [
      -61, 9, 38, 199, 426, 686, 756, 818, 1111, 1181, 1210, 1635, 2060,
      2097, 2192, 2262, 2324, 2394, 2456, 3178,
    ];
    var bl = breaks.length;
    var gy = jy + 621;
    var leapJ = -14;
    var jp = breaks[0];
    var jm = 0, jump = 0;
    if (jy < jp || jy >= breaks[bl - 1]) {
      throw Exception('سال نامعتبر');
    }
    for (var i = 1; i < bl; i += 1) {
      jm = breaks[i];
      jump = jm - jp;
      if (jy < jm) break;
      leapJ = leapJ + _div(jump, 33) * 8 + _div(_mod(jump, 33), 4);
      jp = jm;
    }
    var n = jy - jp;
    leapJ = leapJ + _div(n, 33) * 8 + _div(_mod(n, 33) + 3, 4);
    if (_mod(jump, 33) == 4 && jump - n == 4) leapJ += 1;
    var leapG = _div(gy, 4) - _div((_div(gy, 100) + 1) * 3, 4) - 150;
    var march = 20 + leapJ - leapG;
    if (jump - n < 6) n = n - jump + _div(jump + 4, 33) * 33;
    var leap = _mod(_mod(n + 1, 33) - 1, 4);
    if (leap == -1) leap = 4;
    return {'leap': leap, 'gy': gy, 'march': march};
  }

  static int _j2d(int jy, int jm, int jd) {
    final r = _jalCal(jy);
    return _g2d(r['gy']!, 3, r['march']!) +
        (jm - 1) * 31 -
        _div(jm, 7) * (jm - 7) +
        jd -
        1;
  }

  static List<int> _d2g(int jdn) {
    var j = 4 * jdn + 139361631;
    j = j + _div(_div(4 * jdn + 183187720, 146097) * 3, 4) * 4 - 3908;
    var i = _div(_mod(j, 1461), 4) * 5 + 308;
    var gd = _div(_mod(i, 153), 5) + 1;
    var gm = _mod(_div(i, 153), 12) + 1;
    var gy = _div(j, 1461) - 100100 + _div(8 - gm, 6);
    return [gy, gm, gd];
  }

  static int _g2d(int gy, int gm, int gd) {
    var d = _div((gy + _div(gm - 8, 6) + 100100) * 1461, 4) +
        _div(153 * _mod(gm + 9, 12) + 2, 5) +
        gd -
        34840408;
    d = d - _div(_div(gy + 100100 + _div(gm - 8, 6), 100) * 3, 4) + 752;
    return d;
  }

  static Jalali fromGregorian(int gy, int gm, int gd) {
    final jdn = _g2d(gy, gm, gd);
    return _d2j(jdn);
  }

  static Jalali _d2j(int jdn) {
    final gy = _d2g(jdn)[0];
    var jy = gy - 621;
    final r = _jalCal(jy);
    final jdn1f = _g2d(gy, 3, r['march']!);
    var jd, jm, k;
    k = jdn - jdn1f;
    if (k >= 0) {
      if (k <= 185) {
        jm = 1 + _div(k, 31);
        jd = _mod(k, 31) + 1;
        return Jalali(jy, jm, jd);
      } else {
        k -= 186;
      }
    } else {
      jy -= 1;
      k += 179;
      if (r['leap'] == 1) k += 1;
    }
    jm = 7 + _div(k, 30);
    jd = _mod(k, 30) + 1;
    return Jalali(jy, jm, jd);
  }

  List<int> toGregorian() => _d2g(_j2d(jy, jm, jd));

  static Jalali now() {
    final dt = DateTime.now();
    return fromGregorian(dt.year, dt.month, dt.day);
  }

  bool isLeapYear() => _jalCal(jy)['leap'] == 0;

  int monthLength() {
    if (jm <= 6) return 31;
    if (jm <= 11) return 30;
    return isLeapYear() ? 30 : 29;
  }

  int weekDay() {
    final g = toGregorian();
    return (DateTime(g[0], g[1], g[2]).weekday + 1) % 7;
  }

  String format() => '$jy/${_two(jm)}/${_two(jd)}';

  String monthName() => monthNames[jm - 1];

  String pretty() => '$jd ${monthNames[jm - 1]} $jy';

  static String _two(int n) => n < 10 ? '0$n' : '$n';

  @override
  String toString() => format();
}
