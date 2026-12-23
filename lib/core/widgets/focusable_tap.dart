import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Where a focused item settles in its scrolling list: 0 is the leading
/// edge, 1 the trailing edge.
const _scrollAlignment = 1 / 3;

/// Wraps any widget in a focusable, D-pad-activatable region for Android TV.
///
/// Primary input is the D-pad remote: select/enter/gameButtonA activate [onTap],
/// and the MENU key activates [onMenu] for secondary actions (e.g. favourite).
///
/// Mouse clicks (emulator) are also handled via [GestureDetector].
/// Long-press is intentionally removed — TV remotes cannot hold a button.
class FocusableTap extends StatefulWidget {
  const FocusableTap({
    super.key,
    required this.onTap,
    required this.builder,
    this.onMenu,
    this.focusNode,
    this.autofocus = false,
    this.onFocusChange,
  });

  /// Null while the action is unavailable: the item keeps focus but offers no
  /// activation.
  final VoidCallback? onTap;

  /// TV remote MENU button (KEYCODE_MENU / LogicalKeyboardKey.contextMenu).
  /// Use for secondary actions (e.g. favourite) unreachable via D-pad select.
  final VoidCallback? onMenu;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<bool>? onFocusChange;

  /// Called every build with the current focus state.
  final Widget Function(BuildContext context, bool focused) builder;

  @override
  State<FocusableTap> createState() => _FocusableTapState();
}

class _FocusableTapState extends State<FocusableTap> {
  bool _focused = false;
  bool _hovered = false;
  // Guard against queued ensureVisible callbacks firing after focus moved
  // away (fast D-pad presses queue multiple callbacks; cancel on focus loss).
  bool _pendingScroll = false;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (v) {
        setState(() => _focused = v);
        widget.onFocusChange?.call(v);
        if (!v) {
          _pendingScroll = false;
          return;
        }
        _pendingScroll = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_pendingScroll) return;
          _pendingScroll = false;
          // Hold the item a third of the way into its list, clear of the
          // overscan edges. ScrollPosition.ensureVisible scrolls only the
          // nearest list; Scrollable.ensureVisible would move every ancestor.
          final state = Scrollable.maybeOf(context);
          if (state == null) return;
          final ro = context.findRenderObject();
          if (ro == null || !ro.attached) return;
          state.position.ensureVisible(
            ro,
            alignment: _scrollAlignment,
            duration: still
                ? Duration.zero
                : const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
          );
        });
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final k = event.logicalKey;
        if (k == LogicalKeyboardKey.select ||
            k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.gameButtonA) {
          widget.onTap?.call();
          return KeyEventResult.handled;
        }
        if (widget.onMenu != null && k == LogicalKeyboardKey.contextMenu) {
          widget.onMenu!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      // GestureDetector kept for emulator mouse-click testing.
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: widget.builder(context, _focused || _hovered),
        ),
      ),
    );
  }
}
