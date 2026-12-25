import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';

class Session {
  static String myId = '';
  static bool isAdmin = false;

  static String sessionId = '';
  static String authToken = '';

  static Map<String, String> authHeaders({bool jsonContent = false}) => {
        if (jsonContent) 'Content-Type': 'application/json',
        if (myId.isNotEmpty) 'X-User-Id': myId,
        if (authToken.isNotEmpty) 'X-Session-Token': authToken,
      };

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    myId = prefs.getString('my_id') ?? '';
    isAdmin = kAdminPersonIds.contains(myId);
    sessionId = prefs.getString('session_id') ?? '';
    authToken = prefs.getString('user_session_token') ?? '';
  }

  static Future<void> setAuthToken(String token) async {
    authToken = token.trim();
    final prefs = await SharedPreferences.getInstance();
    if (authToken.isEmpty) {
      await prefs.remove('user_session_token');
    } else {
      await prefs.setString('user_session_token', authToken);
    }
  }

  static void reset() {
    myId = '';
    isAdmin = false;
    sessionId = '';
    authToken = '';
  }
}
