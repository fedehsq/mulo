/// The design system's spacing, radii, sizes and thresholds.
///
/// The values come from the Stitch mockups in `docs/design/mockups/` (the
/// spacing from the Tailwind configuration, `theme.extend.spacing`), reduced to
/// a step-4 scale and a few radius roles. A mockup carries many more distinct
/// measures than are needed — it is not a scale, it is the sediment of choices
/// made one screen at a time.
///
/// That is why the groups collapse onto their centres and **each constant says
/// in its comment which mockup values it absorbs**: if a pixel-by-pixel
/// comparison shows a gap, that is where to look.
/// Copying them all would mean carrying the noise in instead of the system,
/// and no screen would know any more which value to pick.
class AppMetrics {
  const AppMetrics._();

  // --- Spacing -------------------------------------------------------------
  // A step-4 scale, with a single step below it.

  /// 2 — only **vertically inside a pill**: a tag, a label above a preview.
  /// With [spaceXs] those pills become as tall as the text next to them and
  /// stop reading as tags.
  ///
  /// It is not a step of the scale: it is not used to separate two elements.
  static const double spaceXxs = 2;

  /// 4 — between an icon and its label.
  static const double spaceXs = 4;

  /// 8 — between elements of the same row.
  static const double spaceSm = 8;

  /// 12 — between rows of a list, and inner padding of a narrow card.
  static const double spaceMd = 12;

  /// 16 — the screen margin, and a card's padding.
  static const double spaceLg = 16;

  /// 24 — between distinct blocks of the same screen.
  static const double spaceXl = 24;

  /// 32 — above and below an isolated area: an empty state, an illustration.
  static const double spaceXxl = 32;

  // --- Radii ---------------------------------------------------------------
  // Five roles, not eighteen measures.

  /// 4 — status tags, bars, tiny pills.
  static const double radiusSmall = 4;

  /// 8 — chips, buttons, fields.
  static const double radiusChip = 8;

  /// 12 — the card.
  static const double radiusCard = 12;

  /// 16 — sheets and dialogs.
  static const double radiusSheet = 16;

  /// 999 — the fully rounded pill. A large number and not `height / 2`: the
  /// radius must not know how tall what it rounds is.
  static const double radiusPill = 999;

  // --- Strokes and elevation -----------------------------------------------

  /// 1 — the border of a card, of a field, of a separator.
  static const double borderWidth = 1;

  /// 2 — the border of what is selected or focused, and the width of a
  /// `strokeWidth`.
  static const double borderWidthStrong = 2;

  /// 0 — surfaces are told apart by colour and a barely hinted shadow
  /// ([AppTheme.cardSurface]), not by Material's elevation. A zero elevation
  /// declared is a decision; left to the default it is Material's theme that
  /// decides in place of the design.
  static const double elevationFlat = 0;

  // --- Glyphs --------------------------------------------------------------

  /// 16 — the icon inside a line of text.
  static const double iconSm = 16;

  /// 20 — the icon of a field or of a button.
  static const double iconMd = 20;

  /// 24 — the navigation icon, and Material's default size.
  static const double iconLg = 24;

  /// 40 — the icon of an empty state or of a heading.
  static const double iconXl = 40;

  /// 8 — the dot of the status light.
  static const double statusDotSize = 8;

  /// 6 — the height of the progress and availability bars. Mockup: `h-1.5`.
  static const double progressBarHeight = 6;

  /// 16 — the diameter of the thumb on the preview's bar. Not in the mockups,
  /// which draw no player: the size of a Material `Slider`'s thumb, so that it
  /// is recognisable as such.
  static const double seekThumbSize = 16;

  /// 24 — the thumb when the bar has keyboard focus: bigger and in the brand's
  /// cyan, instead of a ring around the bar.
  static const double seekFocusedThumbSize = 24;

  /// 40 — the coloured box around a card's icon.
  static const double iconBoxSize = 40;

  /// 32 — the logo in the header (`h-8`) and the privacy note's circle.
  static const double logoSize = 32;

  /// 32 — the drawn circle of the «cancella» button in the search bar
  /// (`w-8 h-8`). The tap area around it stays [minTapTarget].
  static const double clearButtonSize = 32;

  /// 240 — the side of the pairing QR, margin included. Outside the mockups:
  /// large enough to frame it from arm's length, on a desktop window as on a
  /// phone.
  static const double qrSize = 240;

  /// 52 — the height of the search bar. Mockup: `h-13`.
  static const double searchFieldHeight = 52;

  /// 44 — the drawn diameter of a download's round pause/cancel buttons. The
  /// tap area around it stays [minTapTarget].
  static const double roundButtonSize = 44;

  /// 4 — the blur radius of the shadows. Mockup: `shadow-sm` (2px) and the
  /// header's `0 1px 8px`, gathered into one.
  static const double shadowBlur = 4;

  /// 1 — the vertical offset of the shadows.
  static const double shadowOffset = 1;

  // --- Thresholds ----------------------------------------------------------

  /// 48 — **the minimum height of anything that is tapped**, whatever the type
  /// scale says.
  ///
  /// It is the deviation from the design system that always applies and that
  /// must be written first: a system drawn for pages and slides proposes 32 or
  /// 36 buttons that on a phone get missed. Ratios come from the scale; tap
  /// areas do not.
  static const double minTapTarget = 48;

  /// 56 — the height of the header.
  static const double barHeight = 56;

  /// 64 — the height of the bottom navigation bar. Mockup: `h-16`.
  static const double navBarHeight = 64;

  // --- Timings -------------------------------------------------------------

  /// 1 s — half a breath of the status dot: opacity from 1 to 0.5 and back in
  /// two seconds, like the mockup's `animate-pulse`.
  static const Duration pulseHalfPeriod = Duration(seconds: 1);

  /// 250 ms — the colour transition of a control that changes state, like the
  /// Scarica button turning into «In coda».
  static const Duration stateChange = Duration(milliseconds: 250);
}
