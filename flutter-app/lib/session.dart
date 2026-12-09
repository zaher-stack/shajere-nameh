import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';

class Session {
  static String myId = '';
  static bool isAdmin = false;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    myId = prefs.getString('my_id') ?? '';
    isAdmin = kAdminPersonIds.contains(myId);
  }

  static void reset() {
    myId = '';
    isAdmin = false;
  }
}
