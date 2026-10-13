import 'package:shared_preferences/shared_preferences.dart';

class CacheService {
  static const String _keyOnboardingCompleted = 'onboarding_completed';
  static const String _keyDarkThemeEnabled = 'dark_theme_enabled';

  static Future<bool> isOnboardingCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyOnboardingCompleted) ?? false;
  }

  static Future<void> setOnboardingCompleted(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyOnboardingCompleted, value);
  }

  static Future<bool> isDarkTheme() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyDarkThemeEnabled) ?? true;
  }

  static Future<void> setDarkTheme(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyDarkThemeEnabled, value);
  }
}
