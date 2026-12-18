/// The TV's measures: spacing, radii, sizes, for an interface read from three
/// metres away with the remote in hand.
///
/// They are not the phone's (`apps/mulo/lib/theme/app_metrics.dart`)
/// multiplied: a 1080p TV is 960×540 dp, and the screen's edges may fall
/// outside the panel (overscan). The colours are the same, `mulo_shared`'s
/// tokens; the measures are these.
class TvMetrics {
  const TvMetrics._();

  // --- Spacing -------------------------------------------------------------

  static const double spaceSm = 12;
  static const double spaceMd = 18;
  static const double spaceLg = 24;
  static const double spaceXl = 36;

  /// The margin against overscan: 5% of 960×540 dp, 48 at the sides and 27 at
  /// top and bottom. Nothing that is read or chosen goes outside it.
  static const double safeHorizontal = 48;
  static const double safeVertical = 27;

  // --- Radii and borders ---------------------------------------------------

  static const double radiusCard = 16;

  /// The focus ring: from three metres Material's cannot be seen, and with the
  /// remote it is the only way to know where you are.
  static const double focusRingWidth = 4;

  // --- Sizes ---------------------------------------------------------------

  static const double iconLg = 40;
  static const double iconXl = 64;

  /// The QR, framed from the sofa with the phone's camera: large, but with the
  /// instructions beside it within 540 dp of height.
  static const double qrSize = 320;

  /// A card's width, because on 960 dp a full row is too long to read.
  static const double cardMaxWidth = 720;

  /// The player's bar and its thumb, bigger than on the phone.
  static const double playerBarHeight = 8;
  static const double playerThumbSize = 24;

  /// The thumb when the bar has the focus: bigger and in the focus colour,
  /// instead of the ring the other controls have.
  static const double playerFocusedThumbSize = 36;

  /// A control's minimum area, as on the phone: the remote does not tap, but
  /// Android TV's mouse and a touch TV do.
  static const double minTarget = 48;
}
