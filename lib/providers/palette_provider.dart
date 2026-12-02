import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_colors.dart';
import 'persisted_notifier.dart';

/// The colour theme chosen in Settings. Independent of light/dark mode.
class PaletteNotifier extends PersistedNotifier<KivoPalette> {
  static const _key = 'kivo_palette';

  @override
  KivoPalette get initialValue => KivoPalette.paan;

  @override
  KivoPalette? readSaved(SharedPreferences prefs) {
    final saved = prefs.getString(_key);
    for (final palette in KivoPalette.values) {
      if (palette.name == saved) return palette;
    }
    return null;
  }

  @override
  Future<void> writeSaved(SharedPreferences prefs, KivoPalette value) =>
      prefs.setString(_key, value.name);
}

final paletteProvider = NotifierProvider<PaletteNotifier, KivoPalette>(
  PaletteNotifier.new,
);
