#!/usr/bin/env python3
"""Anonymises the survey of series searches, to turn it into a fixture.

    tool/anonymise_search_survey.py <raw-folder> [output-folder]

The raw folder is required: it lives outside the repository, wherever whoever
ran the survey keeps it. The output defaults to
apps/mulo/test/fixtures/search_survey (docs/plans/series_grouping_v2.md,
*The survey as a fixture*).

The raw survey stays out of the repository: real names of files, of whoever
put them on the network, of sites. Here only their shape is kept:

- results that are not video are dropped, and so are those listed in
  `exclude.txt` (one hash per line, picked by hand: every result with sexual
  content);
- the structural tokens of the names stay as they were: markers, numbers,
  extensions, release tags, languages, brackets, stop words;
- every other word becomes an invented word, chosen from a hash of the word
  in lowercase: the same word always becomes the same one (`house` in two
  different series stays a word in common), and a real title does not.
  The query goes through here too.

Each result's hash is new (from the anonymous name and the position): the real
one would point to the file on the network. Read the output before committing
it, like a golden.
"""

import glob
import hashlib
import json
import os
import re
import sys

# Articles and prepositions, left as they were so the fixture stays readable.
# The app no longer treats them apart: in the search they count like the other
# words (docs/plans/series_grouping_v2.md, *Revised 2026-11-18*).
STOP_WORDS = set(
    "il lo la i gli le l un uno una di da del dello della dei degli delle "
    "a in e the of an and".split()
)

# The language and subtitle tags: the app's title cleanup removes them, and
# the fixture keeps them real.
LANGUAGES = set(
    "ita italian italiano eng english spa spanish castellano esp español "
    "espanol latino es en it multi dual sub subs".split()
)

# The words of the markers and of whole seasons.
MARKER_WORDS = set(
    "s e x ep episode episodio puntata season stagione part parte cd "
    "complete completa".split()
)

# The release tags that appear in the survey: with no person's or site's name
# in them, and useful to see that the title drops them.
RELEASE_NOISE = set(
    "480p 576p 720p 1080p 2160p x264 x265 h264 h265 hevc avc xvid divx aac "
    "ac3 eac3 dts dd ddp atmos dvdrip bdrip brrip hdrip webrip web dl webdl "
    "hdtv bluray rip hdtvmux dlmux dlrip webmux bdmux dvdmux mux satrip dvd "
    "dvb vhs hd fhd uhd nf amzn dsnp hdr dv proper repack av1".split()
)

VIDEO_EXTENSIONS = set(
    "3gp asf avi divx flv m2ts m4v mkv mov mp4 mpe mpeg mpg ogm ogv rm rmvb "
    "ts vob webm wmv".split()
)

KEEP = STOP_WORDS | LANGUAGES | MARKER_WORDS | RELEASE_NOISE | VIDEO_EXTENSIONS

_LANGUAGE_CODES = "ita|italian|eng|english|spa|spanish|esp|es|en|it"

# The tokens with digits that tell the name's structure, not who wrote it.
STRUCTURAL = re.compile(
    r"^(?:"
    r"\d+"
    r"|s\d{1,3}(?:e\d{1,4})*"
    r"|e\d{1,4}|ep\d{1,4}"
    r"|\d{1,2}x\d{1,4}"
    r"|\d{3,4}p"
    r"|[xh]26[45]"
    r"|ddp?\d|ac3|eac3"
    r"|\d{1,2}b"
    r"|cd\d"
    rf"|subs?(?:{_LANGUAGE_CODES})"
    rf"|(?:{_LANGUAGE_CODES})subs?"
    r")$",
    re.IGNORECASE,
)

# The letters of the invented words: no `s`, `e`, `x`, `p` or `h`, which
# next to a digit could give rise to a marker or a tag.
CONSONANTS = "bdfgklmnrtvz"
VOWELS = "aiou"

_word = re.compile(r"[^\W_]+")
# Single letters separated by dots or spaces (`M.F.A.T`, `A A D R`, `V.O.S.`):
# an acronym, and a single word to change. Letter by letter it would stay as
# it is, because a letter alone is kept.
_letter_run = re.compile(r"(?<![^\W_])[^\W\d_](?:[.\s]+[^\W\d_])+(?![^\W_])")
_letter = re.compile(r"[^\W\d_]")
_runs = re.compile(r"[^\W\d_]+|\d+")


def invented(lower, salt):
    """An invented word for [lower]: it depends on the word and on [salt]."""
    digest = hashlib.sha256(f"{salt}:{lower}".encode("utf-8")).digest()
    letters = []
    for i in range(max(3, min(10, len(lower)))):
        pool = CONSONANTS if i % 2 == 0 else VOWELS
        letters.append(pool[digest[i] % len(pool)])
    return "".join(letters)


def with_case_of(original, replacement):
    if len(original) > 1 and original.isupper():
        return replacement.upper()
    if original[0].isupper():
        return replacement.capitalize()
    return replacement


class Mapping:
    """The words to change, collected first and assigned in alphabetical
    order: two different words on the same invented word would create a word
    in common that was not in the survey, so the second one tries another
    salt. Alphabetical order, not reading order, makes the same folder always
    give the same output."""

    def __init__(self, texts):
        self.by_word = None
        words = set()
        self.collect = words.add
        for text in texts:
            self.text(text)
        self.collect = None
        self.by_word = {}
        taken = set(KEEP)
        for lower in sorted(words):
            salt = 0
            while invented(lower, salt) in taken:
                salt += 1
            self.by_word[lower] = invented(lower, salt)
            taken.add(self.by_word[lower])

    def word(self, word):
        if len(word) == 1 or word.lower() in KEEP:
            return word
        if self.by_word is None:
            self.collect(word.lower())
            return word
        return with_case_of(word, self.by_word[word.lower()])

    def token(self, token):
        if token.lower() in KEEP or STRUCTURAL.match(token):
            return token
        # Letters and digits run together (`adriipo95`, `MG01`): the digits
        # stay, the letters are changed.
        return _runs.sub(
            lambda run: run[0] if run[0].isdigit() else self.word(run[0]),
            token,
        )

    def letters(self, run):
        """An acronym of single letters: the letters change, the separators do not."""
        found = _letter.findall(run)
        key = "".join(found).lower()
        if key in KEEP:
            return run
        if self.by_word is None:
            self.collect(key)
            return run
        replacement = iter(self.by_word[key] * len(found))
        return _letter.sub(
            lambda letter: with_case_of(letter[0], next(replacement)), run
        )

    def text(self, text):
        text = _letter_run.sub(lambda match: self.letters(match[0]), text)
        return _word.sub(lambda match: self.token(match[0]), text)


def slug(text):
    return re.sub(r"\W+", "_", text).strip("_")


def main():
    if len(sys.argv) < 2:
        sys.exit("usage: tool/anonymise_search_survey.py <raw-folder> [output-folder]")
    raw = os.path.expanduser(sys.argv[1])
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out = (
        sys.argv[2]
        if len(sys.argv) > 2
        else os.path.join(root, "apps/mulo/test/fixtures/search_survey")
    )
    excluded = set()
    with open(os.path.join(raw, "exclude.txt"), encoding="utf-8") as lines:
        for line in lines:
            line = line.strip()
            if line and not line.startswith("#"):
                excluded.add(line.lower())

    surveys = []
    for path in sorted(glob.glob(os.path.join(raw, "*__*.json"))):
        with open(path, encoding="utf-8") as source:
            surveys.append(json.load(source))
    mapping = Mapping(
        [survey["query"] for survey in surveys]
        + [item["file_name"] for survey in surveys for item in survey["results"]]
    )
    os.makedirs(out, exist_ok=True)
    for survey in surveys:
        query = mapping.text(survey["query"])
        results = []
        for item in survey["results"]:
            if item["file_type"] != "video" or item["hash"].lower() in excluded:
                continue
            name = mapping.text(item["file_name"])
            order = len(results)
            results.append(
                {
                    "hash": hashlib.md5(f"{order}:{name}".encode("utf-8")).hexdigest(),
                    "name": name,
                    "size_bytes": item["size_bytes"],
                    "sources": item["network_sources"],
                    "complete_sources": item["network_complete_sources"],
                    "file_type": item["file_type"],
                }
            )
        # A survey without videos (the archives) is no use for grouping.
        if not results:
            continue
        target = os.path.join(out, f"{slug(query)}__{survey['file_type']}.json")
        with open(target, "w", encoding="utf-8") as fixture:
            json.dump(
                {"query": query, "file_type": survey["file_type"], "results": results},
                fixture,
                ensure_ascii=False,
                indent=1,
            )
            fixture.write("\n")
        print(target, len(results))


if __name__ == "__main__":
    main()
