import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'app_icon.dart';
import 'focus_ring.dart';
import 'focusable_tap.dart';

/// A labelled remote action, always a pill. Resting: a panel-coloured block.
/// Focused: filled with the focus colour, ringed, and text switched to ink.
class TvButton extends StatelessWidget {
  const TvButton({
    super.key,
    required this.onTap,
    required this.child,
    this.icon,
    this.focusNode,
    this.autofocus = false,
    this.primary = false,
    this.navigation = false,
    this.selected = false,
    this.outlined = false,
    this.height = AppSpacing.buttonHeight,
    this.onFocusChange,
  });

  final VoidCallback onTap;
  final Widget child;

  final AppIconData? icon;
  final FocusNode? focusNode;
  final bool autofocus;

  /// The screen's main action: drawn in the text colour so it stands out.
  final bool primary;

  /// A choice in a list: transparent until selected or focused.
  final bool navigation;
  final bool selected;

  /// Sits on a panel-coloured surface: edged in [KivoColors.muted] at rest so
  /// it still reads as a button against the same fill.
  final bool outlined;
  final double height;
  final ValueChanged<bool>? onFocusChange;

  @override
  Widget build(BuildContext context) {
    final c = KivoColors.of(context);
    final theme = Theme.of(context);

    return Semantics(
      button: true,
      selected: navigation ? selected : null,
      child: FocusableTap(
        focusNode: focusNode,
        autofocus: autofocus,
        onTap: onTap,
        onFocusChange: onFocusChange,
        builder: (_, focused) {
          final fill = focused
              ? c.focus
              : primary
              ? c.text
              : navigation && !selected
              ? Colors.transparent
              : c.panel;
          final ink = focused || primary ? c.ink : c.text;
          return FocusRing(
            focused: focused,
            radius: AppSpacing.pill,
            child: Container(
              constraints: BoxConstraints(minHeight: height),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              decoration: BoxDecoration(
                color: fill,
                border: outlined
                    ? Border.all(color: focused ? fill : c.muted, width: 1.5)
                    : null,
                borderRadius: BorderRadius.circular(AppSpacing.pill),
              ),
              child: DefaultTextStyle.merge(
                style: theme.textTheme.labelLarge?.copyWith(color: ink),
                child: IconTheme.merge(
                  data: IconThemeData(color: ink, size: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon case final icon?) ...[
                        AppIcon(icon),
                        const SizedBox(width: 7),
                      ],
                      Flexible(child: child),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
