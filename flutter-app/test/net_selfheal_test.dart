import 'package:bagzadeh_baneh/net_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Net.resetClient — zombie pool self-heal', () {
    test('closes the shared client and creates a fresh one on next use', () {
      final a = Net.client;
      Net.resetClient();
      final b = Net.client;
      expect(identical(a, b), isFalse);
      // چند بار ریست پشت‌سرهم هم امن است.
      Net.resetClient();
      Net.resetClient();
      expect(Net.client, isNotNull);
    });
  });
}
