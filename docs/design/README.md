# The design system, as it was delivered

This is where the **local copy** of the design system or of the mockup goes:
the exported page, the PDF, the tokens as the designer delivered them.

It is the source of truth, and `lib/theme/` is a translation of it kept in step
by hand: when a screen and the mockup disagree, the mockup wins.

One thing to do **before** looking at it: check that its assets resolve. An
exported mockup almost always loads its stylesheet and its fonts from a path
next to itself. If that path is missing the page opens anyway, but every
`var(--…)` falls back to its default and the result reads as a different,
flatter design. Implementing that render faithfully then costs a round of
«fixes» to a UI that was already right.

## What is here

The app's four Stitch mockups, in `mockups/`: for each screen the exported HTML
page and the PNG it renders to (`1_cerca_file`, `2_download_trasferimenti`,
`3_stato_rete`, `4_impostazioni`). The colours of `lib/theme/app_tokens.dart`
come from the Tailwind configuration inside those pages, the measures of
`app_metrics.dart` from the same pages.

The rule above applies here the other way round: the pages have **no** assets
next to them. They load Tailwind, the fonts and Material Symbols from CDNs, and
the logo from a `googleusercontent` address. So they **need the network to
render faithfully** — offline they open unstyled, and look like a different
design — and the logo may disappear the day that address expires. The PNG next
to each page is the reference that remains when that happens.

## The brand

`brand/` holds the two references delivered for the new name:
`icon_reference.png` (the app icon) and `naming_reference.png` (the name
proposals; the one chosen is number 1, «Mulo.» with the cyan dot). The vector
that translates them lives in `tool/brand/`, and the icons are regenerated with
`tool/brand_icons.sh`: when the icon and the reference disagree, the reference
wins — except for the deviation written down in
`tool/brand/mulo_foreground.svg`, the mark shrunk and re-centred for the round
mask of the adaptive icon.
