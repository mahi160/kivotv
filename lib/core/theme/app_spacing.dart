/// Layout tokens for Kivo, in dp for a 960×540 dp TV screen.
abstract final class AppSpacing {
  // ── Base scale ───────────────────────────────────────────────────────────
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 14.0;
  static const md = 24.0;
  static const lg = 34.0;
  static const xl = 48.0;

  // ── TV layout ────────────────────────────────────────────────────────────
  /// Left/right screen margin, inside the TV overscan safe area.
  static const tvEdge = 40.0;

  /// Top screen margin.
  static const tvTop = 24.0;

  /// Height of buttons in top bars and the player deck.
  static const buttonHeight = 36.0;

  /// The one focus treatment: a ring this thick, [focusGap] outside the item.
  static const focusWidth = 3.0;
  static const focusGap = 2.0;

  /// Room a scrolling list needs around its items so focus rings aren't clipped.
  static const focusBleed = focusWidth + focusGap + 2;

  /// Player channel list: panel width and row pitch (row + gap). The pitch
  /// must match the ListView itemExtent so jump-to-current stays accurate.
  static const tvSidebarWidth = 360.0;
  static const tvSidebarTile = 56.0;

  /// The small radius shared by tiles, rows and cards.
  static const radius = 4.0;

  /// Every button: large enough to round fully at any height (radii clamp).
  static const pill = 999.0;

  /// The frosted glass surface, used only over video.
  static const glassRadius = 18.0;

  /// Logo artwork area (iptvidn cards are 139×117 above the printed name).
  static const logoAspect = 139 / 117;
}
