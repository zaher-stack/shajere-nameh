import 'package:bagzadeh_baneh/home_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('home family-search action selects Search, not Chat', () {
    HomeTab? selectedTab;

    familySearchAction((tab) => selectedTab = tab)();

    expect(selectedTab, HomeTab.search);
    expect(selectedTab!.index, 2,
        reason: 'HomeShell index ۲ به SearchScreen نگاشت شده است');
    expect(selectedTab, isNot(HomeTab.chat));
  });
}
