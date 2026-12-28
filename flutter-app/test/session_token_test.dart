import 'package:bagzadeh_baneh/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'my_id': 'JR4HI',
      'user_session_token': 'tok-abc-123',
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    Session.reset();
  });

  test('refreshTokenFromPrefs fills empty in-memory token from storage', () async {
    expect(Session.authToken, isEmpty);
    await Session.refreshTokenFromPrefs();
    expect(Session.authToken, 'tok-abc-123');
    expect(Session.myId, 'JR4HI');
  });

  test('refreshTokenFromPrefs never overwrites a live token', () async {
    Session.authToken = 'live-token';
    await Session.refreshTokenFromPrefs();
    expect(Session.authToken, 'live-token');
  });

  test('refreshTokenFromPrefs tolerates missing token', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    Session.reset();
    await Session.refreshTokenFromPrefs();
    expect(Session.authToken, isEmpty);
  });
}
