import 'package:flutter/material.dart';

import '../language.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'app_icon.dart';

/// A label in the chosen app language; English when [bangla] is null.
///
/// Takes its colour from the surrounding [DefaultTextStyle] (or [style]), so
/// it reads correctly on a resting or a focused fill.
class BiLabel extends StatelessWidget {
  const BiLabel(this.english, this.bangla, {super.key, this.style});

  final String english;
  final String? bangla;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final bn = bangla;
    return Text(
      bn == null ? english : context.tr(english, bn),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: DefaultTextStyle.of(context).style.merge(style),
    );
  }
}

/// A round glyph for a button on the remote: round because the buttons are.
class RemoteKey extends StatelessWidget {
  const RemoteKey.label(String this.label, {super.key, this.inverted = false})
    : icon = null;
  const RemoteKey.icon(
    AppIconData this.icon, {
    super.key,
    this.inverted = false,
  }) : label = null;

  final String? label;
  final AppIconData? icon;

  /// For a key drawn on a focused (focus-filled) button.
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    final c = KivoColors.of(context);
    final fill = inverted ? c.ink : c.text;
    final glyph = inverted ? c.focus : c.ink;
    return ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minWidth: 26),
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(AppSpacing.pill),
        ),
        child: switch (icon) {
          final icon? => AppIcon(icon, size: 15, color: glyph),
          null => Text(
            label ?? '',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              height: 1,
              color: glyph,
            ),
          ),
        },
      ),
    );
  }
}

/// "What this remote button does", for help bars.
class RemoteHint extends StatelessWidget {
  const RemoteHint(this.remoteKey, this.english, this.bangla, {super.key});

  final RemoteKey remoteKey;
  final String english;
  final String? bangla;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      remoteKey,
      const SizedBox(width: 7),
      BiLabel(
        english,
        bangla,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: KivoColors.of(context).text),
      ),
    ],
  );
}

/// A row of [RemoteHint]s that shrinks rather than overflows on small screens.
class RemoteHintBar extends StatelessWidget {
  const RemoteHintBar({super.key, required this.hints, this.gap = 24});

  final List<RemoteHint> hints;
  final double gap;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      children: [
        for (final (i, hint) in hints.indexed) ...[
          if (i > 0) SizedBox(width: gap),
          hint,
        ],
      ],
    ),
  );
}
