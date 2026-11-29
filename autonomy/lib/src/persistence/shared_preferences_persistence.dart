import 'package:shared_preferences/shared_preferences.dart';
import 'persistence.dart';

class SharedPreferencesPersistence implements Persistence {
  static const String _key = 'autonomy_settings_v1';
  SharedPreferences? _prefs;

  @override
  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
  }

  @override
  Future<String?> read() async {
    return _prefs?.getString(_key);
  }

  @override
  Future<void> write(String data) async {
    await _prefs?.setString(_key, data);
  }

  @override
  Future<void> close() async {
    _prefs = null;
  }
}
