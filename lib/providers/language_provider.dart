import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/language.dart';
import 'persisted_notifier.dart';

/// The UI language chosen in Settings.
class LanguageNotifier extends PersistedNotifier<AppLanguage> {
  static const _key = 'kivo_language';

  @override
  AppLanguage get initialValue => AppLanguage.english;

  @override
  AppLanguage? readSaved(SharedPreferences prefs) {
    final saved = prefs.getString(_key);
    for (final language in AppLanguage.values) {
      if (language.name == saved) return language;
    }
    return null;
  }

  @override
  Future<void> writeSaved(SharedPreferences prefs, AppLanguage value) =>
      prefs.setString(_key, value.name);
}

final languageProvider = NotifierProvider<LanguageNotifier, AppLanguage>(
  LanguageNotifier.new,
);
