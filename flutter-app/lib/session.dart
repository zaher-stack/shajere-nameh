import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';

class Session {
  static String myId = '';
  static bool isAdmin = false;

  static String sessionId = '';

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    myId = prefs.getString('my_id') ?? '';
    isAdmin = kAdminPersonIds.contains(myId);
    sessionId = prefs.getString('session_id') ?? '';
  }

  static void reset() {
    myId = '';
    isAdmin = false;
    sessionId = '';
  }
}
