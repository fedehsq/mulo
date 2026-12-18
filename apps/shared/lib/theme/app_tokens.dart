import 'package:flutter/painting.dart';

/// The design system's colours, by **role**.
///
/// Source: the Tailwind configuration of the Stitch mockups in
/// `docs/design/mockups/*.html`
/// (`tailwind.config.theme.extend.colors`), i.e. a Material 3 palette
/// generated around the midnight blue `#021064`. Each token says in its
/// comment which mockup name it comes from: if a comparison with the PNG shows
/// a mismatch, that is where to look.
///
/// Three rules that hold whatever the upstream design system.
///
/// **A token has a role, not a colour.** `primary` says "identity and
/// structure", not "purple". A token named `purple` forces whoever redoes the
/// theme to choose between a name that lies and a rename in every screen.
///
/// **No semi-transparent token.** A colour at 14% changes value depending on
/// what is behind it, and the first one to put it on white gets a grey that
/// is not in the system. If the design draws it transparent, here that
/// transparency is written **already composited** on the intended background.
/// The only declared exceptions are [shadow] and [playerScrim]: a shadow and
/// a scrim over a video are transparency by definition, and there is no known
/// background beneath.
///
/// **One variant only, until the design draws two.** Deriving a dark theme
/// from a light one means choosing dozens of colours with no source of truth,
/// and the golden gallery would show tokens nobody approved.
class AppTokens {
  const AppTokens._();

  // --- Brand ---------------------------------------------------------------
  // The identity and structure hue: headers, active state, accents.

  /// The main hue. Mockup: `primary`.
  static const Color primary = Color(0xFF021064);

  /// The slightly lighter variant, for the send icon and the gradients.
  /// Mockup: `primary-container`.
  static const Color primaryDeep = Color(0xFF1E2A78);

  /// Soft surface of the main hue: background of an icon, of a circle.
  /// Mockup: `primary/10` composited on white.
  static const Color primarySoft = Color(0xFFE6E7EF);

  /// Thin neutral-lavender border. Mockup: `outline-variant`.
  static const Color primarySoftBorder = Color(0xFFC6C5D3);

  /// Text and icons on [primary] or [primaryDeep]. Mockup: `on-primary`.
  static const Color onPrimary = Color(0xFFFFFFFF);

  // --- Action / secondary ---------------------------------------------------
  // The mockup's cyan: download speed, count badges, good availability. It is
  // not the buttons' colour, which stay midnight blue.

  /// The accent. Mockup: `secondary`.
  static const Color accent = Color(0xFF00677F);

  /// Soft surface of the accent. Mockup: `secondary/10` composited on white.
  static const Color accentSoft = Color(0xFFE6F0F2);

  /// Text and icons on [accent]. Mockup: `on-secondary`.
  static const Color onAccent = Color(0xFFFFFFFF);

  /// The bright cyan: the gradients' tail, the «In corso» badge.
  /// Mockup: `secondary-container`.
  static const Color accentBright = Color(0xFF00D2FF);

  /// Text on [accentBright]. Mockup: `on-secondary-container`.
  static const Color onAccentBright = Color(0xFF00566A);

  // --- Surfaces ------------------------------------------------------------
  // A blue-lavender scale, not a grey one: it is what gives the mockup its
  // tone.

  /// The screen's background. Mockup: `surface` / `background`.
  static const Color background = Color(0xFFF8F9FF);

  /// The background of a card or a sheet, on [background].
  /// Mockup: `surface-container-lowest`.
  static const Color surface = Color(0xFFFFFFFF);

  /// A card's inner box: availability box, banner, health row.
  /// Mockup: `surface-container-low`.
  static const Color surfaceLow = Color(0xFFEFF4FF);

  /// Search field, unselected chip. Mockup: `surface-container`.
  static const Color surfaceAlt = Color(0xFFE5EEFF);

  /// Focused field, «Scarica» button, the controls' circle.
  /// Mockup: `surface-container-high`.
  static const Color surfaceHigh = Color(0xFFDCE9FF);

  /// Count badge, the bars' track. Mockup: `surface-container-highest` /
  /// `surface-variant`.
  static const Color surfaceHighest = Color(0xFFD3E4FE);

  /// The divider between a card's rows. Mockup: `surface-container`.
  static const Color border = Color(0xFFE5EEFF);

  // --- Text ----------------------------------------------------------------

  /// The reading text, and the title. Mockup: `on-surface`.
  static const Color textPrimary = Color(0xFF0B1C30);

  /// The label, the caption, the metadata. Mockup: `on-surface-variant`.
  static const Color textSecondary = Color(0xFF454651);

  /// The file name under the title, the placeholder. Mockup: `outline`.
  static const Color textMuted = Color(0xFF767682);

  /// The text of what cannot be tapped.
  static const Color textDisabled = Color(0xFF9AA1AC);

  // --- States --------------------------------------------------------------
  // Four, each with its soft surface: a state colour on the screen's
  // background does not read, and every screen would end up inventing its own
  // lightened background.

  /// Succeeded, completed, optimal: the text. Mockup: `emerald-700`.
  static const Color success = Color(0xFF047857);

  /// Soft surface. Mockup: `emerald-500/10` composited on white.
  static const Color successSoft = Color(0xFFE7F8F2);

  /// The dot and the full bar. Mockup: `emerald-500`.
  static const Color successBright = Color(0xFF10B981);

  /// The mint-green tail of the recommended card's gradient.
  /// Mockup: `tertiary-fixed`.
  static const Color successGlow = Color(0xFF6FFBBE);

  /// Waiting, to be checked, expiring soon.
  static const Color warning = Color(0xFFB07B00);
  static const Color warningSoft = Color(0xFFFBF1D9);

  /// Error, destructive, expired. Mockup: `error` / `error-container`.
  static const Color danger = Color(0xFFBA1A1A);
  static const Color dangerSoft = Color(0xFFFFDAD6);

  /// Text and icons on [danger]. Mockup: `on-error`.
  static const Color onDanger = Color(0xFFFFFFFF);

  /// Informative, neutral. Mockup: `secondary`, like [accent].
  static const Color info = Color(0xFF00677F);
  static const Color infoSoft = Color(0xFFE6F0F2);

  // --- Player --------------------------------------------------------------
  // The mockups draw no player: these are ours. A video wants an almost black,
  // neutral background around it — on a light one the edges glare, on the
  // brand blue the screen looked like a test page — with just a hint of the
  // midnight blue, so it does not clash with the rest of the app.

  /// The background of the player's screen and, on the phone and the computer,
  /// of the bands around the video.
  static const Color playerSurface = Color(0xFF0A0B12);

  /// The bars around a video narrower than the screen, on the TV: true
  /// black, as every player draws them. [playerSurface]'s hint of blue,
  /// beside a film's real blacks, read as grey on a television.
  static const Color playerLetterbox = Color(0xFF000000);

  /// The bar's track, where the file is not there yet.
  static const Color playerTrack = Color(0xFF3A3E4C);

  /// Text and icons on [playerSurface].
  static const Color onPlayer = Color(0xFFFFFFFF);

  /// The caption on [playerSurface]: readable, but not eye-catching.
  static const Color onPlayerMuted = Color(0xFFA9ADBA);

  /// The scrim at the bottom of the video under the controls laid over it (the
  /// TV): [playerSurface] at 70%. Transparent by necessity, like [shadow]:
  /// beneath it is the video, which no composited colour can predict.
  static const Color playerScrim = Color(0xB30A0B12);

  // --- Outside the system --------------------------------------------------

  /// The shadow of cards, header and bottom bar. Mockup:
  /// `rgba(30,42,120,0.06)` (header and bar) and `shadow-sm` (cards), merged
  /// into one: transparent, like [playerScrim], because a composited shadow
  /// does not exist.
  static const Color shadow = Color(0x0F1E2A78);

  /// The only absence of colour allowed. It is not a design colour.
  static const Color transparent = Color(0x00000000);
}
