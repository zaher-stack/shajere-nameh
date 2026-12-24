import 'package:bagzadeh_baneh/search/advanced_search_field.dart';
import 'package:bagzadeh_baneh/search/search_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shared search controls return selected category options',
      (tester) async {
    SearchOptions? selected;
    var query = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdvancedSearchField(
            onChanged: (value, options) {
              query = value;
              selected = options;
            },
            decoration: const InputDecoration(hintText: 'جستجو'),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'سقز');
    await tester.pump(const Duration(milliseconds: 220));
    expect(query, 'سقز');
    expect(selected?.names, isTrue);

    await tester.tap(find.byKey(const ValueKey('advanced-search-options')));
    await tester.pumpAndSettle();
    expect(find.text('جستجوی پیشرفته'), findsOneWidget);
    expect(find.text('نام‌ها'), findsOneWidget);
    expect(find.text('زندگینامه'), findsOneWidget);
    expect(find.text('همهٔ واژه‌ها'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('search-category-biography')));
    await tester.pumpAndSettle();
    final ignoreCase = find.byKey(const ValueKey('ignore-search-case'));
    await tester.ensureVisible(ignoreCase);
    await tester.tap(ignoreCase);
    await tester.pumpAndSettle();
    final ignoreMarks = find.byKey(const ValueKey('ignore-search-marks'));
    await tester.ensureVisible(ignoreMarks);
    await tester.tap(ignoreMarks);
    await tester.pumpAndSettle();
    await tester.tap(find.text('اعمال جستجو'));
    await tester.pumpAndSettle();

    expect(selected, isNotNull);
    expect(selected!.biography, isFalse);
    expect(selected!.names, isTrue);
    expect(selected!.ignoreCase, isFalse);
    expect(selected!.ignoreDiacriticsAndSymbols, isFalse);
    expect(query, 'سقز');
  });
}
