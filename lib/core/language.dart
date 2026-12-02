import 'package:flutter/widgets.dart';

/// UI language chosen in Settings. Channel names and sources stay as given.
enum AppLanguage { english, bangla }

/// Makes the chosen [AppLanguage] available to every widget below it.
class LanguageScope extends InheritedWidget {
  const LanguageScope({
    super.key,
    required this.language,
    required super.child,
  });

  final AppLanguage language;

  @override
  bool updateShouldNotify(LanguageScope oldWidget) =>
      language != oldWidget.language;
}

extension Translate on BuildContext {
  /// English when no [LanguageScope] is above (e.g. isolated widget tests).
  AppLanguage get language =>
      dependOnInheritedWidgetOfExactType<LanguageScope>()?.language ??
      AppLanguage.english;

  /// [bangla] in Bangla mode, else [english].
  String tr(String english, String bangla) =>
      language == AppLanguage.bangla ? bangla : english;
}
