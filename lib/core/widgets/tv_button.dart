import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'focusable_tap.dart';

/// A labelled remote action with a focus outline that does not shift its content.
class TvButton extends StatelessWidget {
  const TvButton({
    super.key,
    required this.onTap,
    required this.child,
    this.focusNode,
    this.autofocus = false,
    this.primary = false,
    this.navigation = false,
    this.selected = false,
  });

  final VoidCallback onTap;
  final Widget child;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool primary;
  final bool navigation;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final palette = AppColors.of(dark);
    final canvas = theme.scaffoldBackgroundColor;
    final raised = dark
        ? AppColors.darkSurfaceVariant
        : AppColors.lightSurfaceVariant;

    return Semantics(
      button: true,
      selected: navigation ? selected : null,
      child: FocusableTap(
        focusNode: focusNode,
        autofocus: autofocus,
        onTap: onTap,
        builder: (_, focused) {
          final radius = BorderRadius.circular(24);
          final filled = primary || (navigation && focused);
          final ink = filled ? canvas : palette.text1;
          return Container(
            constraints: const BoxConstraints(minHeight: 48),
            margin: primary
                ? const EdgeInsets.all(AppSpacing.tvFocusWidth)
                : null,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: filled
                  ? palette.text1
                  : navigation && !selected && !focused
                  ? Colors.transparent
                  : raised,
              borderRadius: radius,
            ),
            foregroundDecoration: focused
                ? BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(
                      color: AppColors.focus(filled && !primary ? !dark : dark),
                      width: AppSpacing.tvFocusWidth,
                      strokeAlign: primary
                          ? BorderSide.strokeAlignOutside
                          : BorderSide.strokeAlignInside,
                    ),
                  )
                : null,
            child: Center(
              widthFactor: 1,
              child: DefaultTextStyle.merge(
                style: theme.textTheme.labelLarge?.copyWith(color: ink),
                child: IconTheme.merge(
                  data: IconThemeData(color: ink),
                  child: child,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
