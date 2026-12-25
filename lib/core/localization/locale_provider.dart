import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'app_strings.dart';

enum AppLanguage {
  english('en', 'EN', 'English', 'English'),
  hausa('ha', 'HA', 'Hausa', 'Hausa'),
  igbo('ig', 'IG', 'Igbo', 'Asụsụ Igbo'),
  yoruba('yo', 'YO', 'Yoruba', 'Èdè Yorùbá');

  final String code;
  final String shortCode;
  final String englishName;
  final String nativeName;

  const AppLanguage(this.code, this.shortCode, this.englishName, this.nativeName);

  static AppLanguage fromCode(String? raw) {
    final c = (raw ?? 'en').trim().toLowerCase();
    return AppLanguage.values.firstWhere(
      (lang) => lang.code == c,
      orElse: () => AppLanguage.english,
    );
  }
}

/// Manages instant in-app language switching (English, Hausa, Igbo, Yoruba)
/// without depending on Flutter's incomplete built-in Material localizations for `ig`/`yo`.
class LocaleProvider extends ChangeNotifier {
  static const String _prefsKey = 'app_language_code';

  AppLanguage _language = AppLanguage.english;
  bool _isLoaded = false;
  StreamSubscription? _authSub;

  AppLanguage get language => _language;
  String get code => _language.code;
  String get shortCode => _language.shortCode;
  bool get isLoaded => _isLoaded;

  LocaleProvider() {
    _load();
    try {
      _authSub = SupabaseService.client.auth.onAuthStateChange.listen((data) {
        if (data.session != null && _isLoaded) {
          unawaited(_syncToServer(_language.code));
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> _syncToServer(String langCode) async {
    try {
      final session = SupabaseService.client.auth.currentSession;
      if (session == null) return;
      await SupabaseService.client.rpc(
        'set_preferred_language',
        params: {'p_language': langCode},
      );
    } catch (e) {
      debugPrint('LocaleProvider server sync failed: $e');
    }
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey);
      if (saved != null) {
        _language = AppLanguage.fromCode(saved);
      }
      unawaited(_syncToServer(_language.code));
    } catch (e) {
      debugPrint('LocaleProvider load failed: $e');
    } finally {
      _isLoaded = true;
      notifyListeners();
    }
  }

  Future<void> setLanguage(AppLanguage lang) async {
    if (_language == lang) return;
    _language = lang;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, lang.code);
    } catch (e) {
      debugPrint('LocaleProvider save failed: $e');
    }
    unawaited(_syncToServer(lang.code));
  }

  String tr(String key, [Map<String, String>? params]) {
    return AppStrings.get(key, code: _language.code, params: params);
  }
}

extension PayLenzeLocalizationX on BuildContext {
  /// Rebuilds calling widget whenever the user switches language.
  String tr(String key, [Map<String, String>? params]) {
    final provider = Provider.of<LocaleProvider>(this, listen: true);
    return provider.tr(key, params);
  }

  /// Non-listening lookup for callbacks, snackbars, and async handlers.
  String trRead(String key, [Map<String, String>? params]) {
    final provider = Provider.of<LocaleProvider>(this, listen: false);
    return provider.tr(key, params);
  }
}
