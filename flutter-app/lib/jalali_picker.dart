import 'package:flutter/material.dart';
import 'jalali.dart';
import 'theme.dart';
import 'i18n.dart';

Future<Jalali?> showJalaliDatePicker(BuildContext context,
    {Jalali? initial}) async {
  return showDialog<Jalali>(
    context: context,
    builder: (_) => _JalaliPickerDialog(initial: initial ?? Jalali.now()),
  );
}

class _JalaliPickerDialog extends StatefulWidget {
  final Jalali initial;
  const _JalaliPickerDialog({required this.initial});

  @override
  State<_JalaliPickerDialog> createState() => _JalaliPickerDialogState();
}

class _JalaliPickerDialogState extends State<_JalaliPickerDialog> {
  late int year;
  late int month;
  late Jalali today;
  String view = 'day';
  final yearScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (currentCalendar == AppCalendar.gregorian) {
      final g = widget.initial.toGregorian();
      year = g[0];
      month = g[1];
    } else {
      year = widget.initial.jy;
      month = widget.initial.jm;
    }
    today = Jalali.now();
    _scrollToYear();
  }

  @override
  void dispose() {
    yearScroll.dispose();
    super.dispose();
  }

  void _scrollToYear() {
    Future.delayed(const Duration(milliseconds: 250), () {
      if (!mounted || !yearScroll.hasClients) return;
      final offset = (year - (_todayY - 110)) * 46.0 - 120;
      yearScroll
          .jumpTo(offset.clamp(0.0, yearScroll.position.maxScrollExtent));
    });
  }

  int get _todayY =>
      currentCalendar == AppCalendar.gregorian ? today.toGregorian()[0] : today.jy;

  int _monthLength() {
    if (currentCalendar == AppCalendar.gregorian) {
      const lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
      if (month == 2) {
        final leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
        return leap ? 29 : 28;
      }
      return lengths[month - 1];
    }
    return Jalali(year, month, 1).monthLength();
  }

  int _startWeek() {
    if (currentCalendar == AppCalendar.gregorian) {
      return (DateTime(year, month, 1).weekday + 1) % 7;
    }
    return Jalali(year, month, 1).weekDay();
  }

  Jalali _resultForDay(int d) {
    if (currentCalendar == AppCalendar.gregorian) {
      return Jalali.fromGregorian(year, month, d);
    }
    return Jalali(year, month, d);
  }

  void _prev() => setState(() {
        month--;
        if (month < 1) {
          month = 12;
          year--;
        }
      });

  void _next() => setState(() {
        month++;
        if (month > 12) {
          month = 1;
          year++;
        }
      });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: view == 'day' ? _prev : null),
                Row(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () =>
                          setState(() => view = view == 'month' ? 'day' : 'month'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: Text(
                          monthNamesFor(currentCalendar, currentLang)[month - 1],
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: view == 'month'
                                ? Brand.teal
                                : Brand.navy,
                          ),
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        setState(() => view = view == 'year' ? 'day' : 'year');
                        if (view == 'year') _scrollToYear();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: Text(
                          localizeDigits('$year'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color:
                                view == 'year' ? Brand.teal : Brand.navy,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                IconButton(
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: view == 'day' ? _next : null),
              ],
            ),
            const SizedBox(height: 6),
            if (view == 'day') _dayGrid(),
            if (view == 'month') _monthGrid(),
            if (view == 'year') _yearList(),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context, today),
                  child: Text(tr('امروز')),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('انصراف')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dayGrid() {
    final len = _monthLength();
    final startWeek = _startWeek();
    final todayG = today.toGregorian();
    final cells = <Widget>[];
    for (var i = 0; i < startWeek; i++) {
      cells.add(const SizedBox());
    }
    for (var d = 1; d <= len; d++) {
      final isToday = currentCalendar == AppCalendar.gregorian
          ? (todayG[0] == year && todayG[1] == month && todayG[2] == d)
          : (today.jy == year && today.jm == month && today.jd == d);
      cells.add(
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.pop(context, _resultForDay(d)),
          child: Container(
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: isToday ? Brand.teal : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(
                localizeDigits('$d'),
                style: TextStyle(
                  fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
                  color: isToday ? Colors.white : Brand.navy,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Column(
      children: [
        Row(
          children: [
            for (final w in weekdayShortNames(currentLang))
              Expanded(
                child: Center(
                  child: Text(w,
                      style: const TextStyle(
                          fontSize: 12,
                          color: Brand.textMuted,
                          fontWeight: FontWeight.bold)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.1,
          children: cells,
        ),
      ],
    );
  }

  Widget _monthGrid() {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 2.1,
      children: [
        for (var m = 1; m <= 12; m++)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() {
              month = m;
              view = 'day';
            }),
            child: Container(
              margin: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: m == month ? Brand.teal : const Color(0xFFF0F4F8),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(
                  monthNamesFor(currentCalendar, currentLang)[m - 1],
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: m == month ? Colors.white : Brand.navy,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _yearList() {
    final start = _todayY - 110;
    final end = _todayY + 10;
    return SizedBox(
      height: 280,
      child: ListView.builder(
        controller: yearScroll,
        itemExtent: 46,
        itemCount: end - start + 1,
        itemBuilder: (ctx, i) {
          final y = start + i;
          final isSel = y == year;
          return InkWell(
            onTap: () => setState(() {
              year = y;
              view = 'day';
            }),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 40),
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(
                color: isSel ? Brand.teal : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(
                  localizeDigits('$y'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight:
                        isSel ? FontWeight.bold : FontWeight.normal,
                    color: isSel ? Colors.white : Brand.navy,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
