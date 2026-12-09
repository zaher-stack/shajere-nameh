import 'package:flutter/material.dart';
import 'jalali.dart';
import 'theme.dart';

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

  @override
  void initState() {
    super.initState();
    year = widget.initial.jy;
    month = widget.initial.jm;
    today = Jalali.now();
  }

  void _prev() {
    setState(() {
      month--;
      if (month < 1) {
        month = 12;
        year--;
      }
    });
  }

  void _next() {
    setState(() {
      month++;
      if (month > 12) {
        month = 1;
        year++;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final len = Jalali(year, month, 1).monthLength();
    final startWeek = Jalali(year, month, 1).weekDay();
    final cells = <Widget>[];
    for (var i = 0; i < startWeek; i++) {
      cells.add(const SizedBox());
    }
    for (var d = 1; d <= len; d++) {
      final isToday = today.jy == year && today.jm == month && today.jd == d;
      cells.add(
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.pop(context, Jalali(year, month, d)),
          child: Container(
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: isToday ? Brand.teal : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(
                '$d',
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
                    onPressed: _prev),
                Text(
                  '${Jalali.monthNames[month - 1]} $year',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16),
                ),
                IconButton(
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: _next),
              ],
            ),
            Row(
              children: [
                for (final w in Jalali.weekNames)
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
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context, today),
                  child: const Text('امروز'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('انصراف'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
