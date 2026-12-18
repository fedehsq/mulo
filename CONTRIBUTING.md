# Contributing to Mulo.

Thanks for your interest. This project keeps its architecture written down and
**tested**: before changing code, read [CLAUDE.md](CLAUDE.md). It is the
rulebook — layers, dependency injection, theming, localization, testing — with
the reason behind each rule, and the guard tests fail when a rule is broken.
What each dependency is for is in [TECH-STACK.md](TECH-STACK.md).

## Setup

The Flutter version is pinned in `.fvmrc`. Install [fvm](https://fvm.app) and
run every command through it — `fvm flutter …`, `fvm dart …` — never through
the `flutter` on your `PATH`. This is not a preference; all three of these
were observed:

- The goldens depend on the SDK: rounded corners are antialiased differently
  from one version to the next, and under another SDK every image with a radius
  in it fails although nothing in the theme changed.
- Another SDK re-resolves `pubspec.lock` on the first `pub get`. A lock file
  rewritten by a test run is the sign of the wrong SDK: put it back, do not
  commit it.
- Switching SDKs leaves `.dart_tool/hooks_runner` with a kernel the other one
  cannot load, and the suite dies with `Invalid kernel binary format version`
  until that folder is deleted.

```sh
fvm install
fvm flutter pub get
```

The scripts in `tool/` go through fvm on their own. `.vscode/settings.json`
points the editor at the same version, and a guard test keeps the two equal.
Building and running the app is described in
[docs/development.md](docs/development.md#build-and-run).

## Tests

Everything runs on the host, no device needed. Before opening a pull request,
run the suites your change touches — all of them when in doubt. The app is in
`apps/mulo/`: its commands run there, and the `lib/` and `test/` paths below
are relative to it. From the repository's root:

```sh
(cd apps/mulo && fvm flutter test)                # the app: behaviour, goldens, guard tests (the TV's included)
(cd apps/shared && fvm flutter test)              # what the two apps share
(cd apps/tv && fvm flutter test)                  # the TV app's screens
(cd packages/amule_api && fvm dart test)          # the engine client, pure Dart
(cd packages/amule_engine && fvm flutter test)    # the engine plugin, Dart side
(cd packages/amule_player && fvm flutter test)    # the preview player
(cd packages/amule_mcp && fvm dart test)          # the MCP server, pure Dart
(cd packages/amule_lan && fvm dart test)          # the home sharing client, pure Dart
cd apps/mulo/android && ./gradlew :amule_engine:testDebugUnitTest   # the plugin's Kotlin suite
```

- `apps/mulo/android/gradlew` is written by Flutter on the first Android build, not by
  `pub get`; `fvm flutter build apk --config-only` writes it without building
  anything. Use
  `:amule_engine:testDebugUnitTest`, not `./gradlew test`: the latter also runs
  the release variant, which stops without a signing key.
- `fvm flutter test --exclude-tags golden` runs behaviour only. The goldens
  are generated and compared **on macOS only** — Linux draws a few rounded
  corners differently; on Linux or Windows exclude them, and let CI's macOS
  job check them.
- The committed goldens (`test/theme/goldens/ci/`) draw text as blocks, so
  they do not depend on how a Mac rasterises glyphs. `--update-goldens` also
  writes `test/theme/goldens/macos/`, with the real fonts: not committed, and
  checked only on your machine. Those are the ones to look at.
- After an intentional UI change, `fvm flutter test --update-goldens`, and then
  **open every image that changed** — the real-font ones too — before
  committing. A golden approved without looking records a defect as the
  expected result, and from then on the test defends it.
- The README's screenshots (`docs/images/`) come from
  `test/screenshots/readme_screenshots_test.dart`, skipped by default — the
  phone and desktop ones in `apps/mulo`, the TV ones in `apps/tv`. After a
  UI change they show, regenerate them on a Mac with
  `fvm flutter test --run-skipped --tags screenshots --update-goldens`, and
  look at them like a golden.
- Never use `pumpAndSettle` (guarded): on a screen with a spinner it never
  settles. Pump a fixed number of frames with `test/support/pump.dart`.
- Do not test timing with real delays: inject a clock, or use `fake_async`.
- A new test should be seen failing once: break the code it covers on purpose,
  watch it go red, put it back. One deliberate break per rule under test is
  enough.
- `tool/coverage.sh` measures coverage with generated code excluded, and counts
  the files no test imports as zero.

## Formatting

```sh
tool/format.sh            # format the hand-written Dart files
tool/format.sh --check    # change nothing, exit 1 if something is not formatted
```

Never run `dart format` over a whole tree: it rewrites generated output
(`*.g.dart`, the pigeon bridge, `lib/l10n/generated/`) and buries the real
change under hundreds of reflowed lines. Format only the files you edited, or
use the script.

Generated files are committed and never edited by hand. Regenerate them after
changing their sources: `fvm flutter gen-l10n` (in `apps/mulo`) after an `.arb`,
`fvm dart run build_runner build --delete-conflicting-outputs` (in `apps/mulo`
and in `packages/amule_api`) after an annotated source, and
`(cd packages/amule_engine && fvm dart run pigeon --input pigeons/engine_bridge.dart)`
after the bridge schema.

## Guard tests

`apps/mulo/test/architecture_test.dart` reads the source of the two apps, of
`apps/shared` and of the five packages, and asserts what CLAUDE.md prescribes: the direction of imports
between layers, one place building the HTTP client and one the router, no
colour or measure outside `lib/theme/`, every text in every language, the
engine package blind to the app, `TECH-STACK.md` matching the pubspecs, and
many more.

They exist because architecture that is only written down drifts, and none of
that drift fails a behaviour test. When a guard goes red, there are two honest
fixes: move the code, or change the rule **in both places** — the guard and
CLAUDE.md — in the same commit. Deleting or weakening a guard to make the build
green is the same as never having had the rule. A new guard carries a comment
saying what it caught or what it prevents; that comment is what keeps the next
person from deleting it.

## Changes

- Keep changes surgical: every changed line should trace to the purpose of the
  change. Do not reformat or "improve" adjacent code; clean up only the orphans
  your change created.
- User-visible texts go in **both** `lib/l10n/app_it.arb` (the template) and
  `lib/l10n/app_en.arb`, and are read through `context.l10n`. The product name
  is spelled «Mulo.», with the dot, and a text never puts it mid-sentence.
- A dependency added to a pubspec needs its `###` entry in `TECH-STACK.md`, or
  the guard fails.

### Language

The rule in CLAUDE.md, as it stands today:

- Identifiers, types and public APIs are in **English** — local variables,
  private widgets and test helpers included.
- Every document (`*.md`) is in **English**.
- Comments, doc comments, commit messages, Dart test descriptions, assertion
  `reason:` strings and the messages written for the log (log lines,
  exception and assert messages) are in **English** too — everything a
  developer reads. Until 2026-11-27 they were in Italian; the history before
  that date still is.
- What a person using the app reads lives in the `.arb` files and the native
  resources, in Italian and English. Italian texts use real accents
  (`perché`, never `perche'`); a guard checks them.

A comment explains *why*, not *what*.

### AI-assisted work

The project is set up for coding agents as well as people, and CLAUDE.md is
written for both. Agents that change code load the `karpathy-guidelines` skill
(`.claude/skills/`) first. The session that talks to the person coordinates:
it hands the work to implementer agents and then has a **separate reviewer**
check the result by reading the code, not the implementer's summary. After a
batch of changes, the person — not an agent — runs `/project-review`, which
checks that CLAUDE.md, the README and TECH-STACK.md still describe the code and
then reviews the code itself.

## Pull requests

1. Branch from `main`.
2. Run the suites and `tool/format.sh --check`. CI
   ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs them again,
   plus the Android and macOS builds.
3. Describe what changed and why, and how you verified it. Mention any golden
   you updated, and that you looked at it.

By contributing you agree that your contribution is licensed under the license
of the part of the repository it touches: GPL-3.0 for the app and
`packages/amule_engine`, MIT for `packages/amule_api` and
`packages/amule_player`.

Please follow the [Code of Conduct](CODE_OF_CONDUCT.md). Security issues go
through [SECURITY.md](SECURITY.md), not public issues.
