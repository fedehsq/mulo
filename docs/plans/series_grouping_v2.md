# Series grouping v2 — design plan

Status: phase 1 implemented (2026-11-17); **phase 2's language editions
withdrawn** on 2026-11-18 — see *Revised 2026-11-18: no language rules*,
which overrides every language rule below; phase 3 proposed. Builds on
[series_grouping.md](series_grouping.md) (v1 and its uncommitted
refinements). Every v1 rule not revised here stays.

## Why

v1 groups correctly but reads badly for non-technical Italian users. A
survey of 12 real searches (the MCP server's first 50 of 200 results each):
10 video searches, **499 results → 141 cards, 45 of them series**; plus
«trono di spade» with type *any* (50 results, 13 cards, 3 series) and
*archive* (20 results, no series), counted separately below.

104 of 105 «Inglese» files are Spanish audio; 21 of 26 «Italiano» Gomorra
files are Spanish with Italian subtitles; a show takes 2–6 cards; extras
count as episodes; some markers are missed; «dr house» opens with «House Of
The Dragon»; an episode row is a raw file name.

## Revised 2026-11-18: no language rules

**Owner decision**: the app is for anyone in the world, so the search
grouping holds no rule about languages. On a real search phase 2's editions
made the card flip between editions as results arrived («55 episodi · 8
stagioni» → «43 · 7»), and hid the Italian files behind «Altre lingue».
(Results on eD2k/Kad also vary per search, and the engine keeps 200: that
part is not ours.)

What changed:

- **One card per show, with all its files.** The series key is the title
  (and the year, when it separates two series). No editions, no preferred
  language, no «Altre lingue» link or dialog, no language pill, no «con
  sottotitoli in italiano» note, no «Italiano e altre lingue».
  `seasonDownloadsProvider` takes `(seriesKey, season)`.
- **Representative**: the most available file, ties in the results' order.
- **«Scarica N episodi»**: the representative of each episode, skipping an
  episode any of whose files is queued, requested or downloaded
  («Hai già un'altra versione» stays). A season may mix languages; each
  file's name says which.
- **Removed code**: `SeriesLanguage`, `SeriesEdition`, `editionKeyOf`,
  `preferredEditionOf`, `languageOf` and its grammar (`LanguageReading`, the
  Spanish/subtitle tokens and two-letter pairs), the stop-word list, and the
  texts `seriesLanguage*`, `seriesItalianSubtitlesNote`,
  `seriesOtherLanguages`. `seriesEditionFileCount` is `seriesFileCount`.
- **Title cleanup** still strips release noise and language tags
  (`_languageTags`), only so that `Show.ITA.1x01` and `Show.1x02` are one
  series; it classifies nothing.
- **Relevance**, language-neutral: the query's words, short ones included,
  minus what no title can hold because the parser strips it (marker
  shapes, digits-only words, release noise, the language tags title cleanup
  removes) — `n` words. An entry whose title holds fewer than
  `ceil(2n/3)` of them goes under «Altri risultati»: n=1 or 2 → all, n=3 →
  2, n=4 → 3. «dr house»: House of the Dragon lacks `dr`, demoted (the
  suggested «ignore words under 3 letters» rule could not separate the two,
  since `dr` is the only word that does). «il trono di spade»:
  `Trono.di.Spade` lacks only the article and stays above. «i simpson»:
  «Los Simpson» lacks `i`, demoted — an alias, accepted. The fixture cannot
  show the «dr» case: the anonymiser lengthened `dr` to three letters.
- **Counts while searching**: «N episodi trovati finora» / "N episodes found
  so far" while the search runs; «N episodi · M stagioni» once it ends.
- **Kept**: the marker parser and its phase 1 forms, Extras (episode 0), the
  bracket title fix, the versions inside the episode tile, stable ordering,
  the button transition, the `.emulecollection` label.
- **Fixture** (10 video searches): 25 series, 52 cards — the same totals as
  phase 2, since its editions already shared one card. Dead City season 3:
  «Scarica 8 episodi» (episodes 1–8 in any language; the extra excluded).

## Phase 1 — correct labels — done

Done on 2026-11-17; what was measured and decided is under *Phase 1, as
built* at the end of this section.

Pure changes in `lib/services/episode_names.dart`, `search_grouping.dart`,
`season_downloads.dart` and `lib/models/search_groups.dart`.

### Language is the audio

`SeriesLanguage` gains `spanish`. A file's language is its **audio**; a
subtitle language is a separate fact, `italianSubtitles: bool` on the file's
reading. v1's `_subIta` (`sub[._\s-]?ita`) misses `SUBS.iTA`, so this is a
rewrite, not an extension. The reader, top to bottom:

| Shape | Survey | Audio | Italian subs |
|---|---|---|---|
| `<A> <B> Subs` (`(Spanish.Italian.Subs)`) | 115 | A | if B is Italian |
| `<A> Subs <B>`, `Sub <B>`, `Subs <B>`, `SUBITA` (`ENG.SUBS.iTA`) | 2 | A, or not stated | if B is Italian |
| `<A> Subs` alone (`Spanish subs integrados`) | 2 | not stated | if A is Italian |
| `<A>-<B>`, `<A>+<B>`, `[ES-EN]`, `Spa-Eng`, `MULTI`, `DUAL`, `ITA ENG` | many | several | — |
| `ITA`, `iTALiAN` / `ENG`, `ENGLiSH` | | Italian / English | — |
| `Spanish`, `Castellano`, `SPA`, `Español`, `Latino` | 5+ | Spanish | — |
| none | | not stated | — |

Separators are `.`, `_`, `-`, space; `( )` and `[ ]` are read, not stripped,
for this; A and B are language tokens (`integrados` is not one). Two-letter codes (`es`, `en`, `it`) count only inside a pair
(`[ES-EN]`, `Es+It`, a trailing `en es`): alone, `es` is a Spanish word
(3 names). Italian subtitles over English or unstated audio stay v1's
«Sottotitoli in italiano» edition; over Spanish audio the edition is
Spanish, with the note «con sottotitoli in italiano».

### Episode 0 is «Extra»

An episode 0 inside a season (2 in the survey) is drawn as «Extra», sorted
first, keeps **its own download button**, and is never chosen by
`seasonDownloadsOf`, counted by `episodeCount` or in «N episodi trovati».
A range starting at 0 (`E00-E01`) is treated the same way: its own button,
never in a season download, labelled «Episodi 0–1». Season 0 («Speciali»)
stays its own list with its own action.

### Markers

| Form | Count | Decision |
|---|---|---|
| `S<s> -<ee>-` (`S3 -01-`) | 16 (8 video, 8 *any*) | **Accept**: nothing else has the shape |
| `<s> x <ee>` between ` - ` (`- 4 x 22 -`) | 1 | **Accept** only so; bare `3 x 50` is a pack |
| `<s>.<ee>` (`3.05`) | 1 (+4 `00x1.01`) | Reject: versions, dates, channels |
| marker before the title (`08x18 I Simpson`) | 1 | Reject |
| leading track number (`11 - I Simpson`) | 1 | Reject: «24» is a show |

Titles drop unbalanced brackets and leading punctuation.

### Relevance is a demotion

`groupSearchResults` takes `SearchSession.query`. Its **meaningful words**
are the query lowercased, split like titles, minus Italian and English
articles and prepositions (`il, lo, la, i, gli, le, l, un, una, di, da, del,
della, dei, a, in, the, of, an, and`…, one list in `episode_names.dart`).
An entry — a series by its title, a single result by
`humanizedTitleOf(name)` — that lacks any meaningful word as a whole word is
**demoted**: it goes after every entry that has them all; both parts keep
their order. With no meaningful words nothing moves. «dr house»: House of
the Dragon lacks `dr`, demoted; `house` does not match `Clitterhouse`.

So that «I più disponibili prima» stays true, the demoted part starts under
a divider, «Altri risultati» / "Other results": the label holds within each
part. No divider when either part is empty.

### Phase 1, as built

Measured by `test/services/search_survey_test.dart` on the anonymised
fixture (48 sexual-content results excluded by hand, non-video dropped: 451
results in the 10 video fixtures → 88 cards, 48 series, 40 singles; the
plan's 499 → 141 counted the excluded results):

- Spanish token in an English or Italian edition: **0**.
- Gomorra `(…Spanish.Italian.Subs)`: the **21** files of the main series are
  Spanish with the note (as are the 2 «El origen» ones and the film, alone).
- Episode 0: Dead City S3 Italian reads «Extra» and its season download is
  **8 → 7**. The Trono `EP00` file is in no season download, but it is a
  **single card, not «Extra»**: its name is `eNG.SUBS.iTA.eNG`, which the
  grammar above reads as English audio with Italian subtitles, the
  «Sottotitoli in italiano» edition, of which it is the only file.
- Trono: the **8** `S<n> -<nn>-` names and the `(DivX - ITA]` one join a
  series; `3.05` and `08x18` stay single.
- «dr house»: the three Dr House series and the Dr House singles above the
  divider; both House of the Dragon series (and the other films) below.
- Every v1 table row unchanged (`episode_names_test.dart`).

Decided where the plan left it open:

- **Stop words**: the proposed list plus the articulated forms `dello`,
  `degli`, `delle`, `uno` and `e` («and»): `il lo la i gli le l un uno una di
  da del dello della dei degli delle a in e the of an and`.
- **Divider**: «Altri risultati» / "Other results", as proposed, drawn as a
  label with a rule (`OtherResultsHeading`), an `OtherResultsDivider` entry
  in the list.
- **Spanish tokens** include `Esp` (`[Esp-Eng]` in the survey).
- **Two-letter pairs** count when joined by `-` or `+`, or as the last two
  words of the name; `en es err2` (one name) stays «not stated».
- **Spanish with Italian subtitles** is its own series, apart from Spanish
  without: the note is a property of the whole card.
- **Structure in the query**: before matching, the meaningful words also
  lose what the parser reads as structure and strips from a series title —
  language words and codes, `sub`/`subs` (glued too), `multi`/`dual`,
  marker shapes (`s01`, `1x05`, `e05`, `ep`, `stagione`, `episodio`…) and
  release noise — or «trono di spade ita» demotes every series. Words are
  compared without accents («citta» finds «Città»).
- **Titles** drop every full language word, Spanish included, and `subs`:
  `Show.SPANISH.1x01` and `Show.1x02.SPANISH` are one series. Two-letter
  codes stay in titles.
- **A leading track number** is looked for before dashes become spaces, so
  `11-I.Simpson.12x01` is rejected too; a digit after the dash (`9-1-1`)
  is a title.
- **The anonymiser** maps a run of single letters (`M.F.A.T`, `A A D R`,
  `V.O.S.`) as one word, keeping its separators.
- **Fixture files** are named `<query>__<type>.json`: «trono di spade» has a
  video and an *any* survey (the *archive* one has no video and is not
  written). Result hashes are new, from the anonymised name and position.

## Phase 2 — one card per show — editions withdrawn 2026-11-18

Done on 2026-11-17; what was measured and decided is under *Phase 2, as
built* at the end of this section.

*Withdrawn on 2026-11-18*: the language editions below were removed, see
*Revised 2026-11-18: no language rules*. Kept for the record.

**Revised decision.** v1: «Split by language», one card per language. v2:
**one card per title**, showing one language at a time. The v1 safety rule
stays: no download, single or per season, mixes languages — enforced by the
shown edition.

- `SeriesGroup` holds `editions` (one `SeriesEdition(language,
  italianSubtitles, seasons, fileCount)` per language) and
  `preferredLanguage`. The key drops the language.
- **Preferred edition** (`preferredLanguageOf`, pure): the larger of the
  **Italian** and **not stated** editions (tie: Italian); if neither
  exists, the edition with most files. Spanish or English never beat
  Italian; «not stated» can. Survey: Italian for Trono (25 vs 2), Breaking
  Bad (14 vs 6), Stranger Things (13 vs 4), La casa di carta (30 vs 11),
  Dead City (23 vs 7); not stated for Dr House (17 vs 4, mostly Italian
  episode titles, which «Italian if present» would hide) and Friends.
- The card shows the preferred edition and, when there are others, one
  link «Altre lingue ({count})»: it opens the list of the other editions
  (language, files), and choosing one shows it in the card. The choice is a
  hook in the tab, keyed by series key, reset by a new search.
- **A chosen edition gone on a re-read**: the card shows the preferred one;
  the stored choice applies again if that edition comes back.
- `seasonDownloadsProvider` takes `(seriesKey, language, season)`; counts
  and best availability on the collapsed card are the shown edition's.
- `_sameTitlesTogether` (uncommitted) and its test are **deleted**: one card
  per title leaves nothing to put side by side.

- **«Più lingue» keeps whether Italian is among the audio** (to do with
  this phase; Phase 1 does not record it): `ITA-ENG`, `iTALiAN.DTS.ENGLiSH`
  and `[Es+It]` hold Italian audio, so the edition can say «Italiano e altre
  lingue» or count as Italian for the preferred rule; `[Spanish-English]`,
  `Spa-Eng`, `MULTI` and `DUAL` must not read as possibly Italian.

Still separate cards: `The Office` vs `(US)` / `(UK)` / `(NBC)`,
`Los Simpson` vs `Los Simpsons`, the three Gomorra titles.

### Phase 2, as built

Measured by `test/services/search_survey_test.dart` on the 10 video
fixtures (phase 1 baseline: 48 series, 40 singles, 88 cards):

- **Series cards 48 → 25** (the plan's 45 → 23, on its own counting);
  **all cards 88 → 52**. Singles fall too, 40 → 27: a file alone in its
  language now joins its title as a one-file edition, where phase 1 left it
  a single card.
- Trono **3 → 1**, Breaking Bad **4 → 1**, Stranger Things **6 → 2**.
- Preferred editions: Italian for Trono (26 vs 10 not stated), Breaking Bad
  (15 vs 6), Stranger Things (13 vs 3), La casa di carta (26 vs 11), Dead
  City (23 vs 1), Gomorra (5 Italian over 21 Spanish with the note); not
  stated for Dr House (17 vs 4); «Più lingue» for Friends (9, over 2 not
  stated: with no Italian, files decide).
- No season download holds two languages, on any fixture.

Decided where the plan left it open:

- **«Più lingue» with Italian is its own language**, `italianAndOthers`,
  «Italiano e altre lingue» / "Italian and other languages": `ITA-ENG`,
  `iTALiAN.DTS.ENGLiSH`, `[Es+It]`, `MULTI.ITA`. `several` («Più lingue»)
  is left for `MULTI`, `DUAL`, `Spa-Eng` and the like, so a season download
  never mixes a file with Italian audio and one that may have none. The v1
  row `ITA.ENG` changes accordingly (it was «Più lingue»).
- **The preferred rule** (`preferredEditionOf`, in `search_grouping.dart`):
  when there is an Italian or Italian-and-others edition, among Italian,
  Italian and other languages, and not stated, the one with most files; a
  tie goes in that order. With no Italian, the one with most files overall
  (not stated competes on count only), a tie to the first. `italianAndOthers`
  counts as Italian for the rule but not for the tie. Without that
  restriction a one-file not-stated edition beat ten Spanish files («Los
  Simpson»).
- **An edition is a language plus the subtitles note**: Spanish with
  Italian subtitles stays apart from Spanish without, as in phase 1, so the
  group has `preferred` (an edition), not `preferredLanguage`, and
  `seasonDownloadsProvider` takes `(seriesKey, editionKey, season)`;
  the key is `editionKeyOf(language, note)` — the language name, plus
  `+italianSubtitles` — the one source for the grouping and the UI.
- **Editions are ordered** by file count, a tie to the one met first; the
  «Altre lingue» list is that order minus the one shown.
- **The years** that split a title are now counted per title, not per title
  and language.
- **A series needs two files** across all its editions, not per edition.
- **The list of other languages** is a dialog (`SimpleDialog`): language,
  the note when there is one, and the episodes, as on the card. Choosing
  one shows it; the choice is a hook in the tab, `seriesKey → editionKey`,
  reset by a new search; `SeriesGroup.shownEdition` falls back to the
  preferred one while the chosen edition is missing, and the choice applies
  again when it comes back. Open episode versions are keyed per edition.
- **An edition of extras only** (episode 0) counts no season, and both the
  card and the dialog say «N file» instead of «0 episodi» (the Trono `EP00`
  file, now a one-file «Sottotitoli in italiano» edition of Trono).
- **New texts**: `seriesOtherLanguages`, `seriesLanguageItalianAndOthers`,
  `seriesEditionFileCount`.

### After the first try on a phone (Galaxy, 2026-11-17)

- **Other versions are rows of the episode**, inside its tinted tile under
  a divider: the file name in the secondary style, the availability dot and
  label, the size and the button — what the episode row draws for its own
  file (`_FileFacts`). Full `SearchResultCard`s there read as unrelated
  results.
- **A tap moves nothing.** The representative is the most available file,
  ties in the daemon's order, and the state of the files no longer counts:
  v1's «a file already queued or downloaded represents the episode» made a
  variant swap places with the representative on the read after its
  «Scarica». A queued variant now says «In coda» where it is. «Scarica N
  episodi» skips an episode when **any** of its files is queued, requested
  or downloaded, so a version taken by hand is not doubled. The episode row
  says so in place, «Hai già un'altra versione» under the representative's
  file (`otherVersionTaken`, the rule the season shares), while the
  representative's own button still says «Scarica» — it is not queued, and
  the versions stay closed.
- **The results' order is total**: after complete sources, sources and
  size, the hash without case (`searchSessionFromDto`). Ties came in the
  daemon's order, which could change from one read to the next — and
  «Scarica» re-reads the search.
- **The button changes once**: «Scarica» stays «Scarica», dimmed, while the
  request goes out (no spinner, no «Un attimo…»); «Richiesto» shows as «In
  coda»; the label slot is as wide as the wider of «Scarica» and «In coda»,
  so the button and the text beside it keep their layout; the change
  cross-fades and is announced (`liveRegion`). «Scarica N episodi» keeps
  its label while it works, with the spinner in place of the icon. `actionDownloadWorking` and
  `actionDownloadRequested` are gone.

### Survey 2026-11-18

Fourteen live searches (raw captures outside the repository) showed shows
split in two cards and episodes left as loose results. What changed:

- **The series key is the title's words** (`wordsOf(title).join(' ')`):
  no case, accents or punctuation. «The Office (US)» and «The Office US»
  are one card, `The.Office.UK` and `The.Office.(UK)` one, «Berlín» joins
  «Berlin». The title shown is still the spelling most files use.
- **Years**: a year splits a title only when two different years claim the
  same season and episode on at least two distinct episodes (extras aside):
  one file with a wrong year used to blow a card apart mid-search.
  Otherwise the year is ignored, and it
  appears in a card's title only when it tells two cards with the same
  title apart. `Juego De Tronos (2011|2012|2016|2017|2019)` is one card,
  so are the Doctor Who years, and «Stranger Things» loses «2017».
  Accepted risk: a remake and its original with no episode in common in
  the results (fewer than two in common) merge.
- **A short group token before a bracketed tag** (`TF [ITA] Il Trono di
  Spade 1x04`) is dropped, when a title remains — only 1–4 capitals:
  `Dark [ITA] - Stagione 1 - 1x01` and `Monk [ITA] …` are titles, and
  dropping them made «Stagione 1» a series. `24 [ITA]` has digits and
  stays.
- **Markers**: `- 0103 -` / `- 0704` at the end is season 1–9 and a
  two-digit episode, only between ` - ` separators (or ` - ` and the end);
  a square bracket holding only a marker or a year is unwrapped before the
  bracketed tags go (`Doctor.Who.[2010].[5x10]`). Accepted: a date written
  that way (`Talk Show - 0612 - Ospite`) reads as S6E12, and `- 0100 -` as
  an extra.
- **One numbered season takes the episodes with none**: Chernobyl's
  `Puntata 5 di 5` is a version of `1x05`. Extras and absolute numbers stay
  where they are. By design the fold undoes itself: when a second season
  arrives, the folded episodes go back under «Episodi senza stagione».
- **Absolute numbers** (anime): three or four digits — never a year, nor
  264, 265, 480, 576, 720, 1080, 2160 — followed by ` - `, `.-.` or `..`,
  with no other marker and no other ` - ` between the title and the number
  (`Naruto Shippuden -699 - …`, `One.Piece..152..…`). They count only when
  at least three files of the same title use the form **with at least two
  distinct numbers**: three copies of `Fahrenheit 451 - …` or `The 100 -
  …` are not episode 451 or 100. They go under «Episodi senza stagione»,
  whose «Scarica N episodi» takes them like any season; that group can mix
  absolute numbers and relative ones (`Ep.05`), and the download takes them
  all — accepted. `Apollo 13 - …` and `Area 51 - …` stay films. The
  thresholds are read again at every read, so a third file collapses the
  loose ones into a card — by design. Cost of the excluded numbers: One
  Piece's episode 576 stays loose.
- **A leading counter** is not the title: `9.12 The walking dead` (a dot or
  a comma), and a parenthesis at the very start followed by a space, when
  it holds a number or a hyphen — `(275.0) Doctor Who`, and `(Anime-Ita)
  Naruto Shippuden`, which otherwise kept the Naruto files in a card of
  their own. `(Des)encanto` and `(The Office) 1x01` keep theirs; `(500) Days
  of Summer` loses «(500)», a known loss.

Over the 14 captures: cards 35 → 30, loose results 110 → 33 (Naruto 37 →
0, One Piece 22 → 2, Doctor Who 19 → 8). Not done, an accepted limit: the
same show under titles in two languages (`Juego De Tronos` and `Game of
Thrones`) stays two cards.

## Phase 3 — readable episodes

- **The row**: «Ep. 2 · La strada del re · 550 MB · ●». The title is
  `episodeTitleOf(name)` (pure): the text after the marker up to the first
  release-noise, language, bracket or parenthesis token, cleaned like a
  series title; `null` when empty or only «Episodio N» / «Episode N».
  Tapping the row shows the full file name and the other versions.
- **Versions described**: «1,2 GB · 1080p» (resolution only when the name
  has a token for it), the availability dot and the button; the raw name in
  the secondary style under it.
- **Season header**: «Stagione 3 · 3 episodi trovati». No totals, no gaps.
- The representative rule is the one above (*After the first try on a
  phone*).

## Later, not now

- A representative from the season's majority release group: coherent
  seasons, but possibly slower files, and a release-group reader to write.
- Aliases across languages (`I Simpson` / `Los Simpson`), regional variants
  (`(US)`, `(UK)`), `.rar` season packs, language from episode titles, the
  MCP server (still flat).

## Texts (both `.arb`)

New: `seriesLanguageSpanish`, `seriesItalianSubtitlesNote` («con
sottotitoli in italiano»), `seriesOtherLanguages` («Altre lingue
({count})»), `searchOtherResults` («Altri risultati»), `episodeExtra`
(«Extra»), `episodeShort` («Ep. {number}»), `seasonEpisodesFound` (plural),
`episodeVersionSummary` («{size} · {resolution}»). Keys left unread are
removed (the guard requires a reader).

## The survey as a fixture

- **Raw survey**: outside the repository. The owner keeps it in
  `~/Documenti/mulo-research/series_survey/` (move it there now: it sits in
  a session scratchpad that gets wiped), with `exclude.txt`, the hashes of
  results to drop, picked once by hand: every result with sexual content.
- **`tool/anonymise_search_survey.py`**, committed: reads that folder and
  writes `apps/mulo/test/fixtures/search_survey/<query>.json` (name, size,
  sources, file type, order). It drops non-video and excluded results,
  keeps structural tokens verbatim (markers, numbers, extensions, release
  noise, language tokens, brackets, the stop words), and replaces **every
  other word** by an invented one chosen by a hash of the lowercased word:
  overlaps (`house` in both shows) survive, real titles, uploaders and sites
  do not. Queries go through the same mapping. A person reads the output
  before committing it, like a golden.

## Tests and goldens

- Services: every marker row above; the language table row by row
  (`SUBS.iTA`, `Spanish subs integrados`, a lone `es`); `episodeTitleOf` on
  a hand-written table of 30 fixture names; Extra and `E00-E01` out of
  counts and season downloads; demotion; the preferred rule and its tie;
  hashes in = hashes out on every fixture.
- `search_tab_test.dart`: «Altre lingue» changes what «Scarica N episodi»
  starts; a vanished edition falls back; the divider.
- Gallery (`series_card.png` re-recorded and looked at): one and three
  editions, the subtitles note, Extra, rows with and without a title, a
  multi-episode row, versions open, downloaded, the divider, both languages.

## Acceptance criteria (on the fixture)

Shows are named by the survey query their fixture came from.

Phase 1, over the 10 video fixtures:
- 0 files whose name has a Spanish token in an English or Italian edition.
- The 21 Gomorra `(…Spanish.Italian.Subs)` files: Spanish, with the note.
- The two episode-0 files read «Extra» and are in no season download
  (Dead City S3 Italian: 8 → 7).
- Trono: the 8 `S<n> -<nn>-` names and the bracket one join a series;
  `3.05` and `08x18` names stay single.
- «dr house»: every Dr House entry above the divider, House of the Dragon
  below.
- Every v1 table row unchanged.

Phase 2, over the 10 video fixtures:
- Series cards 45 → 23; all cards 141 → about 110 (86 singles left after
  phase 1). Trono 3 → 1, Breaking Bad 4 → 1, Stranger Things 6 → 2.
- Preferred editions as listed above; no season download holds two
  languages (asserted on every fixture).

Phase 3:
- `episodeTitleOf` matches the 30-name table exactly, and on every marked
  fixture name returns no string containing a release-noise, language,
  bracket or parenthesis token.
- No episode or version row shows a raw name before it is tapped.

## Risks

- **50 of 200 results** per query: the app sees more files and editions;
  the criteria are a floor.
- **«Not stated» preferred** may be English somewhere; one tap away.
- **Demotion** hides a show whose files spell the query differently
  (`Dr. House` vs `Doctor House`) under «Altri risultati», not off the list.

## Open decisions

1. The stop-word list: the proposal above, or shorter.
2. Divider wording: «Altri risultati», or something more explicit.
