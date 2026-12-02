import 'package:flutter/material.dart';

/// The colour roles every Kivo screen draws with.
///
/// Each role has one job: [focus] only marks what the remote is on, [live]
/// only marks live TV and the playing channel. Everything else is a tone of
/// the palette's ground.
@immutable
class KivoColors extends ThemeExtension<KivoColors> {
  const KivoColors({
    required this.night,
    required this.panel,
    required this.panelHi,
    required this.text,
    required this.muted,
    required this.focus,
    required this.live,
    required this.ink,
  });

  /// Screen ground.
  final Color night;

  /// Resting buttons, cards and the selected group.
  final Color panel;

  /// Focused rows and cards that do not fill with [focus].
  final Color panelHi;
  final Color text;

  /// Secondary text, including the Bangla labels.
  final Color muted;
  final Color focus;
  final Color live;

  /// Text and icons on a [focus] or [text] fill.
  final Color ink;

  /// Falls back to Paan dark so widgets mounted without [AppTheme] still paint.
  static KivoColors of(BuildContext context) =>
      Theme.of(context).extension<KivoColors>() ?? KivoPalette.paan.dark;

  @override
  KivoColors copyWith({
    Color? night,
    Color? panel,
    Color? panelHi,
    Color? text,
    Color? muted,
    Color? focus,
    Color? live,
    Color? ink,
  }) => KivoColors(
    night: night ?? this.night,
    panel: panel ?? this.panel,
    panelHi: panelHi ?? this.panelHi,
    text: text ?? this.text,
    muted: muted ?? this.muted,
    focus: focus ?? this.focus,
    live: live ?? this.live,
    ink: ink ?? this.ink,
  );

  @override
  KivoColors lerp(KivoColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? b;
    return KivoColors(
      night: mix(night, other.night),
      panel: mix(panel, other.panel),
      panelHi: mix(panelHi, other.panelHi),
      text: mix(text, other.text),
      muted: mix(muted, other.muted),
      focus: mix(focus, other.focus),
      live: mix(live, other.live),
      ink: mix(ink, other.ink),
    );
  }
}

/// Colour themes offered in Settings, named after everyday Bengali colour.
enum KivoPalette {
  /// Betel-leaf green with marigold focus.
  paan(
    label: 'Paan',
    bangla: 'পান',
    dark: KivoColors(
      night: Color(0xFF0F2620),
      panel: Color(0xFF183A30),
      panelHi: Color(0xFF23513F),
      text: Color(0xFFF7F1E3),
      muted: Color(0xFFB9CBBE),
      focus: Color(0xFFF5A623),
      live: Color(0xFFE5483B),
      ink: Color(0xFF0F2620),
    ),
    light: KivoColors(
      night: Color(0xFFEEF2EC),
      panel: Color(0xFFFFFFFF),
      panelHi: Color(0xFFDCE7DF),
      text: Color(0xFF0F2620),
      muted: Color(0xFF3F5A4D),
      focus: Color(0xFF9A5600),
      live: Color(0xFFC0362B),
      ink: Color(0xFFFFFFFF),
    ),
  ),

  /// Jamun-fruit purple with shapla-pink focus.
  jamun(
    label: 'Jamun',
    bangla: 'জাম',
    dark: KivoColors(
      night: Color(0xFF1D1024),
      panel: Color(0xFF2B1934),
      panelHi: Color(0xFF3D2549),
      text: Color(0xFFF8EEF2),
      muted: Color(0xFFCDB9D3),
      focus: Color(0xFFFFB2C6),
      live: Color(0xFFFF5B4D),
      ink: Color(0xFF1D1024),
    ),
    light: KivoColors(
      night: Color(0xFFF5EFF4),
      panel: Color(0xFFFFFFFF),
      panelHi: Color(0xFFEADDE9),
      text: Color(0xFF25122B),
      muted: Color(0xFF5C4763),
      focus: Color(0xFFA3305C),
      live: Color(0xFFC0362B),
      ink: Color(0xFFFFFFFF),
    ),
  ),

  /// Village-pond teal with saffron focus.
  pukur(
    label: 'Pukur',
    bangla: 'পুকুর',
    dark: KivoColors(
      night: Color(0xFF0B2229),
      panel: Color(0xFF12333C),
      panelHi: Color(0xFF1A4652),
      text: Color(0xFFEEF5F3),
      muted: Color(0xFFA8C4C6),
      focus: Color(0xFFFF8C42),
      live: Color(0xFFF2434F),
      ink: Color(0xFF0B2229),
    ),
    light: KivoColors(
      night: Color(0xFFEDF4F4),
      panel: Color(0xFFFFFFFF),
      panelHi: Color(0xFFD5E6E8),
      text: Color(0xFF0B2229),
      muted: Color(0xFF3B5A60),
      focus: Color(0xFFA9461A),
      live: Color(0xFFC0362B),
      ink: Color(0xFFFFFFFF),
    ),
  );

  const KivoPalette({
    required this.label,
    required this.bangla,
    required this.dark,
    required this.light,
  });

  final String label;
  final String bangla;
  final KivoColors dark;
  final KivoColors light;

  KivoColors colors(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}
