# Series grouping in search — design plan

> The split by language is superseded: see [series_grouping_v2.md](series_grouping_v2.md), *Revised 2026-11-18: no language rules*.

Next iteration: [series_grouping_v2.md](series_grouping_v2.md) (phase 1 implemented).

Status: **phases 1–3 implemented** (parser and grouping in `lib/services/`,
models in `lib/models/`; applied by `searchEntriesProvider` and drawn by
`SeriesCard` in the search tab; «download the season» chosen by
`seasonDownloadsOf` in `lib/services/season_downloads.dart` and started by
`EngineSyncService.startSearchDownloads`). Written on 2026-11-16.

## The feature

A search for something published in episodes — a public-domain serial, a
Creative Commons web series, a course recorded lesson by lesson — returns one
result per file: every episode, often in several releases each, as a flat list
of dozens of cards ordered by sources. Someone who is not technical cannot
tell what is there and what is missing.

The goal: group those results as **Series → Season → Episode**, with the
variants of one episode collapsed behind the best one; then (phase 3) a
«download the season» action.

## What the network gives us

Nothing to group by, so grouping is ours, from file names:

- eD2k and Kad know files, not works: each result is a hash. There is no
  series, season or collection object in a search.
- The protocol has media meta tags (artist, album, title, length…), but they
  are rarely set on video, and `amuleapi` does not expose them: a search
  result is `hash`, `name`, `size_bytes`, `sources`, `already_downloaded`,
  `status`, `file_type` and nothing else (`SearchResultItemDto` in
  `packages/amule_api/lib/src/api/amule_dtos.dart`).
- eMule's `.emulecollection` files exist, but aMule barely supports them and
  they do not appear as groups in a search.

So grouping is done **client-side, by parsing names**, and it must be
conservative: a name that does not parse with confidence is shown exactly as
today.

## Decisions

- **Parse, never guess.** A result joins a group only on an unambiguous
  episode marker and a non-empty title before it. Anything else stays a plain
  card, in its place.
- **Video only.** Only results whose `file_type` is `video` are grouped.
  Archives (`.rar`, `.zip`, `.7z`…) stay single rows even when named after an
  episode: a season pack named `…S01E01…` is not episode 1. Subtitles,
  `.nfo` and the rest are `other`/`document` and stay flat too.
- **A series needs two files.** A lone episode is a plain card: a group of
  one is a click more for nothing.
- **Split by language.** The detected language is part of the series key:
  «Some Show» in Italian and in English are two groups, each labelled with
  its language, so a variant can never stand in for an episode in another
  language. Files with no language token form their own group, «lingua non
  indicata»: they are often in the original language, but that is a guess.
- **Only what was found.** The UI lists the episodes in the results and says
  nothing about missing ones, never «complete» and never a gap: with a
  200-result window sorted by sources, absent from the list is not absent
  from the network.
- **Grouping runs after the anti-fake filter**, so a suspicious file never
  becomes an episode's representative and `filteredFakeCount` is unchanged.
- **The representative of an episode** is, in order: a variant already
  queued or downloaded (the person must see that it is there, and the button
  says so); otherwise the one with the best `availabilityOf` bucket; ties keep
  the daemon's order (`sources.total` desc). No guess at quality from the name:
  1080p is not «better» on a phone with little space.
- **Order of the list.** A series takes the position of its best-ranked
  member, so «Most available first» stays true; ungrouped results keep their
  place. Series with the same title in other languages follow it at once,
  so the choice by language is made side by side. Inside a series, seasons and episodes go in ascending order — that is
  the point of grouping.
- **Computed in the app**, from the results `SearchService` already exposes
  (see *Where it lives*); the engine package and `SearchService` stay as
  they are.
- **«Download the season» came in phase 3**, after grouping alone (see
  *Phases*).
- **The MCP server's `search` stays flat** (see *The MCP server*).

## Parsing rules

One pure function reads a name and returns either nothing or an
`EpisodeMarker` (title prefix, season or none, first and last episode). The
name is first stripped of its extension and of bracketed tags (`[…]`, `{…}`),
as `humanizedTitleOf` already does.

### Markers recognised

Case-insensitive; separators between the parts may be `.`, `_`, `-`, a space,
or nothing. Each marker must sit on a token boundary: not preceded or followed
by a letter or a digit (apart from its own chain of episodes).

| Form | Examples | Reads as |
|---|---|---|
| `S<s>E<e>` | `S01E05`, `s1e5`, `S01.E05`, `S01 E05` | season 1, episode 5 |
| multi-episode | `S01E05E06`, `S01E05-E06`, `S01E05-06` | season 1, episodes 5–6 |
| `<s>x<e>` | `1x05`, `01x05`, `1x105` | season 1, episode 5 / 105 |
| long form | `Season 1 Episode 5`, `Stagione 1 Episodio 5`, `Stagione 1 Ep. 5`, `Stagione 1 Puntata 5` | season 1, episode 5 |
| no season | `Ep.05`, `Ep 5`, `Episode 5`, `Episodio 5`, `Puntata 5` | episode 5, season unknown |

Limits on the numbers: season 0–99 (season 0 is «Speciali» / "Specials"),
episode 0–999. A multi-episode range must be ascending and short (at most
four episodes); otherwise the name is not grouped.

### What is never read as an episode

- **Bare digit runs.** `105` or `0105` as «1x05» is a scene convention, and
  it is exactly how `1080p`, `720`, `2019` or a track number turn into
  episodes. Never.
- **`<s>x<e>` with the wrong widths.** The season is one or two digits, the
  episode two or three: `1920x1080` fails on the season, `2x2019` on the
  episode, `1x1` on the episode. A codec (`x264`, `x265`) has no digits before
  the `x`, so it never matches.
- **A lone `E05`** with no `S` before it: too many release tags look like it.
  Only the spelled-out words (`Ep`, `Episode`, `Episodio`, `Puntata`) count
  without a season.
- **Two markers that disagree** (`S01E05 … 1x06`): ambiguous, not grouped. The
  first marker wins only when the others agree with it.
- **Season packs**: `S01` with no episode, `Season 1 Complete`, `Stagione 1
  Completa`. No episode, no group: they stay single rows.
- **Absolute numbering** (`Some Show - 105`), `Part 1` / `Parte 1`, `CD1`:
  not parsed. Parts of a film are not episodes.

### The series title

The text **before** the marker, normalised:

1. `.` and `_` become spaces; `-` too when the name has no spaces (the same
   rule as `humanizedTitleOf`).
2. Release noise is dropped — the `releaseNoise` tokens of the engine
   package (`release_names.dart`, exported by `amule_api.dart`; `720p`,
   `1080p`, `x264`, `HDTV`, `WEB-DL`, …) — plus language tags: `ITA`, `ENG`, `SUB ITA`, `SUBITA`, `iTALiAN`, `ENGLiSH`,
   `MULTI`, `DUAL`. One list, shared with `humanizedTitleOf` rather than a
   second copy.
3. Whitespace collapsed, a trailing ` - ` dropped.

The **key** is that text lowercased, plus the language and the year (below);
the **displayed title** is the spelling most of the group's files use (on a
tie, the best-ranked file's). An empty title (a
name starting with `S01E05`) means no group. Everything after the marker
(episode title, quality, group) is ignored for the title; the card still
shows the whole file name, as today.

### The language

Read from the tokens of the **whole** name (they usually follow the marker),
as whole words, case-insensitive. One language per file:

| Tokens in the name | Language |
|---|---|
| `SUB ITA`, `SUBITA`, `SUB-ITA` (any other token aside) | Italian subtitles — its own group: the audio is usually the original, and an Italian-audio viewer and a subtitles viewer want different files |
| `MULTI`, `DUAL`, or both an Italian and an English audio token | several languages — its own group: neither Italian nor English alone describes it |
| `ITA`, `iTALiAN` | Italian |
| `ENG`, `ENGLiSH` | English |
| none of these | language not stated |

The rows are checked top to bottom: `ENG SUB ITA` is Italian subtitles,
`ITA ENG` is several languages. Other languages' tokens are not recognised in
v1, and such files fall under «lingua non indicata».

### The year

A year (`19xx`/`20xx`, bare or in parentheses) at the end of the title is
split off it. Merged **only when unambiguous**, within one title and
language: if the files without a year and those with **exactly one** year
share a title, they are one series (the year is a detail some uploaders add);
with **two or more** distinct years, each year is its own series and the
files without a year stay apart too, since nothing says which series they
belong to.

### Examples

Invented names, as the test fixtures will be:

| Name | Result |
|---|---|
| `Some.Show.S01E05.720p.HDTV.x264-GRP.mkv` | «Some Show», language not stated, S1 E5 |
| `some_show_1x05_ITA.avi` | «some show», Italian, S1 E5 — another group than the above |
| `Some.Show.S01E05.ENG.SUB.ITA.mkv` | «Some Show», Italian subtitles, S1 E5 |
| `Some.Show.S01E05.MULTI.mkv` | «Some Show», several languages, S1 E5 |
| `[GRP] Some Show - S01E05-06 - Pilot.mkv` | «Some Show», S1 E5–6 |
| `Some Show Stagione 2 Episodio 3 ITA.mp4` | «Some Show», Italian, S2 E3 |
| `Lecture Series Ep.07.mp4` | «Lecture Series», E7, no season |
| `Other.Show.S01E01.mkv` + `Other.Show.2019.S01E02.mkv` | one series, «Other Show 2019» (one year: merged) |
| `Other.Show.2005.S01E01.mkv` + `Other.Show.2019.S01E01.mkv` + `Other.Show.S01E03.mkv` | three series: 2005, 2019, and the one with no year |
| `Some.Show.S01.Complete.rar` | not grouped (archive, no episode) |
| `Some.Movie.2019.1080p.mkv` | not grouped (no marker) |
| `Some.Show.S01E05.srt` | not grouped (not video) |
| `S01E05.mkv` | not grouped (empty title) |

## Grouping

Over the filtered results, in the daemon's order:

```text
groupSearchResults(List<SearchResultItem>) → List<SearchEntry>

SearchEntry  = SingleResult(item)
             | SeriesGroup(key, title, language, seasons, fileCount)
SeasonGroup  = (season: int?, episodes)
EpisodeGroup = (season: int?, first: int, last: int, representative, variants)
```

- Variants of an episode share the series key, season and episode range. A
  multi-episode file (`E05-06`) is its own episode entry, placed by its first
  episode and labelled «Episodi 5–6»; it is not merged with `E05` alone.
- Episodes with no season go in a season of their own (`season: null`),
  listed last and labelled «Episodi» / "Episodes".
- A series (one title, year and language) with one file dissolves back
  into a `SingleResult`. The year merge runs before this count.
- `language` is a plain enum (`italian`, `english`, `italianSubtitles`,
  `several`, `notStated`); its words are the UI's, through a `switch`, never
  a `label` on the enum.
- Every result appears exactly once in the output: a test asserts that the
  hashes in equal the hashes out, for every fixture.

## Where it lives

In the app, not in the engine package:

- `lib/services/episode_names.dart` — the parser, pure.
- `lib/services/search_grouping.dart` — `groupSearchResults`, pure.
- `lib/models/search_groups.dart` — `SeriesLanguage`, `SearchEntry`,
  `SingleResult`, `SeriesGroup`, `SeasonGroup`, `EpisodeGroup`: presentation
  models over the engine's `SearchResultItem`.
- The release-noise tokens stay in `packages/amule_api`
  (`release_names.dart`), because `humanizedTitleOf` reads them too; the
  package exports them from `amule_api.dart`, not from the UI's
  `models.dart`.
- **Applied by a derived provider** that calls `groupSearchResults` on
  `session.results`, the list `SearchService` already exposes after the
  anti-fake filter. `SearchSession` gains no `entries` field and
  `SearchService` is untouched.

Why the app and not the package: how a series is read and shown — Italian
long forms, ITA/ENG tokens, how variants collapse — is a product choice of
this app, not part of the reusable engine client that may go to pub.dev; and
the package's other consumer, the MCP server, deliberately does not use it.
The anti-fake filter stays in the package because it is a safety rule for
every consumer; that precedent does not apply here.

**Tests**: pure, in `test/services/`. A table of invented
names → expected marker (or none), the false positives above included, each
as a regression; grouping tests built from `aSearchResult(...)` fixtures
(`testing.dart`), covering the representative rule, ordering, the
one-file-dissolves rule, the language split, both year cases of the
examples and the hashes-in-equal-hashes-out invariant. A provider
test that the entries follow the filtered results.

## UI

The search tab (`lib/screens/home/search_tab.dart`) draws the grouped entries
(the derived provider over `session.results`) instead of `session.results`:

- **A `SingleResult`** is today's `_SearchResultCard`, unchanged.
- **A series card**, always collapsed by default — even when it is the only
  group, so the list looks the same whatever came back: the title, its
  language as a `Pill`, «12 episodi · 2 stagioni», the best availability
  among its episodes, a chevron. A tap expands it.
- **Expanded**: a header per season («Stagione 1»), then one compact row per
  episode — «Episodio 5», availability dot, size, the existing
  `DownloadActionButton` acting on the representative. Under it, «Altre 2
  versioni» expands the variants as ordinary `_SearchResultCard`s, each with
  its own button.
- Expansion state lives in the tab (a hook), keyed by series key and episode,
  so the 2 s re-reads do not collapse what the person opened; a new search
  resets it. Cards keep `ValueKey`s (series key, hash) for the same reason the
  result cards are keyed by hash today.
- The header's badge still counts **files**
  (`searchResultsReadyBadge(session.results.length)`).

The mockup (`docs/design/mockups/1_cerca_file.html`) has no grouped state.
The new cards are composed from the existing surfaces (`cardSurface`,
`insetSurface`, `Pill`, the availability dot) and tokens; no new colours. Rows
and the expand targets floor at 48dp. The mockup copy gains the grouped state
when it is designed, since the mockup wins on disagreement.

### Texts (`.arb`, IT and EN)

| Key | Italian | English |
|---|---|---|
| `seriesEpisodeCount` | «{count} episodi» (plural) | "{count} episodes" |
| `seriesSeasonCount` | «{count} stagioni» (plural) | "{count} seasons" |
| `seasonTitle` | «Stagione {number}» | "Season {number}" |
| `seasonSpecials` | «Speciali» | "Specials" |
| `episodesWithoutSeason` | «Episodi» | "Episodes" |
| `episodeTitle` | «Episodio {number}» | "Episode {number}" |
| `episodeRangeTitle` | «Episodi {first}–{last}» | "Episodes {first}–{last}" |
| `episodeVariantsShow` | «Altre {count} versioni» (plural) | "{count} other versions" |
| `episodeVariantsHide` | «Nascondi le altre versioni» | "Hide the other versions" |
| `seriesLanguageItalian` | «Italiano» | "Italian" |
| `seriesLanguageEnglish` | «Inglese» | "English" |
| `seriesLanguageItalianSubtitles` | «Sottotitoli in italiano» | "Italian subtitles" |
| `seriesLanguageSeveral` | «Più lingue» | "Several languages" |
| `seriesLanguageNotStated` | «Lingua non indicata» | "Language not stated" |
| `seriesExpand` / `seriesCollapse` | semantics and tooltip | same |

Numbers go through placeholders with a `format`, per *Localization*.

### Golden gallery

The new cards arrive in the gallery with their variants: series collapsed,
expanded, an episode with its variants open, an episode already downloaded, a
multi-episode row, a season-less group, a long title wrapping, every language
pill (the longest, «Sottotitoli in italiano», included). In both
languages: «Altre 2 versioni» and "2 other versions" differ in width.

## «Download the season» — phase 3

What was built:

- It acts on one season of one series group, and a group is one language, so
  a season download never mixes languages. The action says how many files
  it will start — «Scarica {count} episodi» / «Scarica l'episodio», "Download
  {count} episodes" / "Download the episode" — not «the season»: the episodes
  found may be three out of ten, and «Scarica la stagione» read as all of
  them.
- **Which files**: `seasonDownloadsOf` (pure, `lib/services/season_downloads.dart`,
  reached through `seasonDownloadsProvider`): one representative per episode,
  only where that episode's own button would say «Scarica» (the same
  `downloadButtonStateFor`), so queued, requested and downloaded episodes are
  skipped. Multi-episode files are skipped when every episode they hold has a
  single file. The action is hidden when nothing is left.
- **Free space on the total**, all or nothing: the same check as a single
  file (`missingSpaceFor` with the disk-copies factor, `activeQueueBytes` and
  the engine's stop threshold) over the sum of the sizes, in
  `EngineSyncService.missingSpaceForResults`. It is asked **before** the
  confirmation: a season that does not fit is refused at once («Questi
  episodi non ci stanno», with the missing bytes), never after the person
  said yes.
- A confirmation before starting: «Scarico 8 episodi, 3,2 GB».
- **`EngineSyncService.startSearchDownloads`, in the package**, returning
  `SearchDownloadsOutcome` (started, failed by hash). In the package and not
  in the app because the space check needs what only the service has (the
  stop threshold, the queue, the copies factor), and calling
  `startSearchDownload` once per file would wait for each to be listed —
  ten files, ten waits. It checks the space again, starts the files in
  sequence, marks each accepted one as requested at once (so its row stops
  saying «Scarica» during the wait), waits once for all, and re-reads the
  search once.
- **Partial failure** is reported, not rolled back: «6 di 8 episodi in coda»,
  and the failed ones keep their own buttons. Cancelling started downloads
  behind the person's back would be worse.

It came after grouping, not with it: grouping alone answers «what is there»;
a bulk action multiplies the cost of a wrong guess (a misparsed name, a fake
that passed the filter), and needs its own confirmation and partial-failure
UI.

## The MCP server

`packages/amule_mcp`'s `search` stays flat: the grouping lives in the app,
and the server never sees it. Its
instructions already tell the agent to decline commercial series, the agent
reads file names well enough to group a handful of results itself, and a
season shape in the payload would invite exactly the bulk download the tools
are built to avoid (the agent shows at most five results and downloads only
what the person chose). If ever wanted, an optional `episode: {season,
first, last}` per result, never a season tool.

## Known limits

- **Missing episodes are invisible.** The app reads at most
  `searchResultsWindow` (200) results, sorted by sources: a rare episode can
  fall outside the window, or not be on the network right now. So the UI
  lists only what it found and never says a season is complete or that an
  episode is missing.
- **Unparseable names** stay flat: a series with half its files named
  `Some Show 105.mkv` shows half grouped, half not.
- **Language comes from the name only.** A file tagged wrongly lands in the
  wrong group, and an untagged one in «lingua non indicata» whatever its
  audio. One series can show as several groups, one per language.
- **Two series with one title** merge when nothing sets them apart in the
  prefix, or when only one of them carries a year next to yearless files.
- A popular season with many variants can fill the 200-result window on its
  own and push everything else out.
- **A title word `Dual` or `Multi`** is read as a language tag: a show named
  «Dual …» loses that word from its title and lands among «più lingue».

## Phases

1. **Parser and grouping**, pure, in the app's `lib/services/` and
   `lib/models/`, with the name tables as tests. No UI, nothing applied: reviewable on its own.
2. **Grouped search in the app**: the derived provider, the
   series/season/episode cards, variants, expansion, the `.arb` texts, the
   gallery. Downloads stay one file at a time.
3. **«Download the season»**, as above, once phase 2 has been used on real
   searches.
4. **Later, if asked for**: tokens for more languages, the MCP `episode`
   field.

## CLAUDE.md changes it will need

In the same commit as the code:

- The app's tree: `lib/services/` gains `episode_names` and
  `search_grouping`; *Models and Mapping* lists the search groups among the
  presentation models. The engine package's `models/` notes `release_names`,
  exported for the app's parser.
