import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device preferences are deliberately separate from account and financial data.
class AppPreferences extends ChangeNotifier {
  static final shared = AppPreferences();
  ThemeMode themeMode = ThemeMode.system;
  Locale locale = const Locale('vi');
  String baseCurrency = 'VND';

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    themeMode = ThemeMode.values.firstWhere(
      (mode) => mode.name == prefs.getString('appearance.theme'),
      orElse: () => ThemeMode.system,
    );
    locale = Locale(
      prefs.getString('appearance.language') == 'en' ? 'en' : 'vi',
    );
    notifyListeners();
  }

  Future<void> setTheme(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString('appearance.theme', mode.name)) {
      throw StateError('Unable to save preferences');
    }
    themeMode = mode;
    notifyListeners();
  }

  Future<void> setLanguage(String language) async {
    if (!['vi', 'en'].contains(language)) return;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString('appearance.language', language)) {
      throw StateError('Unable to save preferences');
    }
    locale = Locale(language);
    notifyListeners();
  }

  Future<void> useAccountDefaults({
    required String language,
    required String currency,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (!prefs.containsKey('appearance.language')) {
      locale = Locale(language == 'en' ? 'en' : 'vi');
    }
    baseCurrency = currency;
    notifyListeners();
  }

  void setCurrency(String currency) {
    if (baseCurrency == currency) return;
    baseCurrency = currency;
    notifyListeners();
  }
}
