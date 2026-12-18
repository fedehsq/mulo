---
name: project-review
description: Manual review of the project as it stands, launched by the user with /project-review [component] (optionally followed by a path or a git range to narrow it). Works from inside a component or from a folder that holds several. Checks that CLAUDE.md, TECH-STACK.md and README still describe the code, that every rule has a guard and every guard a rule, that generated artefacts are current, then reviews the hand-written code for bugs, security holes, performance traps, dead code and over-engineering. Works the same whether the changes are uncommitted, committed or already pushed. Reports first, fixes only what is mechanical.
disable-model-invocation: true
---

# Project review

A review of the project **as it stands now**, usually run after several
changes have accumulated. It is a review of the code, not of a diff: whether
the work is uncommitted, committed or pushed long ago makes no difference to
what gets read. It answers two questions, in this order:

1. **Do the documents still tell the truth about the code?**
2. **Is the code correct, safe, lean and tested?**

The order matters. These projects keep their architecture in `CLAUDE.md` and
pin it with guard tests, on the principle that *architecture that is only
written down drifts*. A batch of changes is exactly when it drifts: a folder
appears that the document says "does not exist yet", a command is renamed and
the README still teaches the old one, a dependency arrives without its line in
`TECH-STACK.md`. None of that fails a behaviour test, and every one of those
misleads the next person — or the next agent, which reads `CLAUDE.md` as
instructions and will faithfully follow a sentence that stopped being true.

## Which project

Claude may be started inside a component or in a folder that holds several —
a monorepo, or a root with the back end, the front end and the mobile app side
by side, each with its own `CLAUDE.md`, README and build. **"The project" is
one component**:

- the folder named as the first argument, as a path from the working
  directory (`/project-review laravel_skeleton`, or
  `skeletons/laravel_skeleton` when the same name exists in two places);
- with no argument, the working directory, if it is a component itself — it
  has its own `CLAUDE.md` and its own build;
- otherwise, ask which component. Do not guess, and do not review them all.

Every path, document and command below is relative to that folder, and its
`CLAUDE.md` is the specification — not a sibling's, whose stack and rules are
different. When Claude was started from a folder above the component, every
`CLAUDE.md` and README in the folders between the working directory and the
component is part of the specification too: they hold the method that applies
to every component, and the list of components.

## Ground rules

- **Report before you touch.** Findings first, with evidence. Fix without
  asking only what is mechanical (see *What you may fix*). The rest is a
  decision, and it is the user's.
- **A rule and its guard change together, or not at all.** When code and a rule
  disagree there are two honest outcomes: move the code, or change the rule *in
  both places* — the document and the guard test — in the same commit. Never
  edit a rule so the code passes, never weaken or delete a guard to get green,
  and never decide on your own which of the two is wrong when it is not obvious.
- **Evidence or silence.** Every finding names a file and a line, and says what
  you observed — not what you suspect. "This might be slow" is not a finding;
  "`ItemResource` reads `$this->owner` and `index()` does not eager-load it: one
  query per row" is.
- **You coordinate; agents do the heavy work.** You keep the inventory, the
  report and the conversation with the user. Whatever produces long output or
  touches files goes to agents, which return the outcome, not the transcript
  — see *Who does what, and in which order*.
- **Generated and third-party code is out.** Read what people wrote:
  dependencies, build output and anything a generator owns are reviewed by
  re-running the generator, not by reading its output.

## Who does what, and in which order

The phases run in this order, and a phase that changes files never overlaps
another one: the working tree, the suite and the generators are shared, and a
break planted by one agent turns another agent's guard red, or reads to a
reader as a real defect.

1. **You:** the scope and the inventory (Step 1), the documents and the
   commands (Step 2). The documents are the specification you report against,
   so you read them yourself.
2. **The checks agent:** the baseline (Step 3). It is the **only** agent that
   runs generators or the full set of checks — now, and again at the end.
   Other agents may run the tests that cover their own change, and the
   formatter on the files they touched, to verify their work.
3. **Readers, in parallel, read-only:** one per layer, given its files from the
   inventory, the rules for that layer and Step 5; and one *cross-cutting
   reader*, given the whole inventory, the documents-against-code checks of
   Step 4 and *What only a whole-project review sees*, which no single layer
   can see. Each returns findings with file and line, and what it read in full
   and what it sampled. None of them changes a file.
4. **Break agents, one after another:** the deliberate breaks of Step 4, after
   the readers are done.
5. **You:** the report, and the user's choice.
6. **Fixes:** the mechanical list to one agent; the chosen items to implementer
   agents, in parallel only on disjoint files. They do not run generators: each
   says what needs regenerating, and the checks agent regenerates once, then
   runs the checks again. A separate reviewer agent reads the result against
   the items; what it finds goes back to the agent of that item, and the
   checks agent runs again after that rework. What is still wrong then goes
   back to the user as open.

**Nobody wipes the person's work.** The review runs on uncommitted changes as
well, so the tree may not be clean when it starts. Every agent that changes
files records `git status` first and leaves it as it found it, by undoing its
own edits — never with `git checkout`, `git restore` or `git stash` over
files it did not touch.

## Step 1 — Establish the scope

**The default scope is the whole project**: every hand-written file, the tests
and the documents. Do not derive the scope from git state — "nothing to push"
does not mean "nothing to review", and a skill that reviews only what is
unpushed reviews nothing the day it is run after a push.

The user can narrow it by passing an argument, and then that is the scope:

- a path or a layer (`app/Services`, `tests/`) — review that, plus the
  documents' claims about it;
- a git range or a base (`a1b2c3d..`, `main`, "gli ultimi 10 commit") — review
  the files that range touched, as they are *now*, plus whatever they call.

Git history is still worth reading, as a **map of where to look first**, not as
a fence: `git log --stat -20` shows what is fresh, and fresh code is where the
defects and the undocumented decisions are. Start there, then cover the rest.

**Build the inventory, do not estimate it.** `git ls-files` is the list of
what the project owns; subtract what a generator owns — the documents say
which folders those are, and the formatter's exclude list usually agrees.
What remains is what you read. Without the list, "I reviewed everything"
quietly becomes "I opened what looked interesting", and nobody can tell.

Group the inventory by layer, and note what you are leaving out and why
(generated, vendored). That list is the spine of the report. Keep your own
context light: you hold the inventory and write the report, and the reading
is done by the readers of phase 3, one per layer plus the cross-cutting one.
Say in the report what was read in full and what was sampled. A review that
silently covered a third of the code reads as a clean bill of health for all
of it.

## Step 2 — Learn the project's own rules and commands

Read `CLAUDE.md` in full — not skimmed: it is the specification you are
reviewing against — and, when Claude was started above the component, the
`CLAUDE.md` and README of every folder in between. Then `README.md`,
`TECH-STACK.md`, and the index of any domain rule files the project ships
(`.claude/skills/*/SKILL.md`), reading the rule files that match the layers
in scope.

From those documents, extract the commands the project itself prescribes: the
test suite, the formatter in check mode, the architecture check, the
generators. **Use those, not your defaults** — the project may pin its
toolchain (`mise.toml`, `.fvmrc`, `.nvmrc`) and a command run with the wrong
interpreter proves nothing. When the pin and a documented command disagree —
the README says `flutter test`, `.fvmrc` says another version — **the pin
wins**, and the disagreement is a finding: it usually means the repository was
produced with a toolchain other than the one it declares.

## Step 3 — Take a baseline

Give this step to one agent — the *checks agent* — with the commands and the
pin from Step 2 and the paragraphs below. It returns, for each check, green or
red; for each red one, what failed and the comment of the guard; whether the
run changed tracked files, and that it put them back; and what could not run.
Not the output of the suite. The same agent, or a fresh one with the same
brief, runs the checks again after the fixes, and returns the comparison.

Run the full suite, the formatter in check mode and any architecture check
*before changing anything*. Record what is green and what is red. A red guard
is already a finding: read its comment, which says what it is there to prevent.

If something is red that your later fixes did not cause, you need to be able to
say so.

Two things a baseline can do to you. It can **change tracked files** — a
lockfile re-resolved, a snapshot rewritten: copy aside the files the person
had already changed before running, compare `git status` with the one taken
before, put back only what the run touched, and report it, because a
check that rewrites the repository is a finding of its own. And it can be
**unable to run** — a browser build, a native library, a device: do not
install anything; say under *Coperto* what could not be checked and what it
would have covered.

## Step 4 — Documents against code

Go through each document and check every claim that can be checked. The
defects below are the ones that actually occur; look for each deliberately.

**Statements that have expired.** Search for the vocabulary of the provisional:
"not yet", "does not exist yet", "arrives with", "until", "for now", "will be",
"non c'e' ancora", "arriva con", "manca". Each one was true on the day it was
written. Check whether it still is.

**Names that point nowhere.** Every path, file, folder, class, command, script
and config key the documents mention must exist. Extract them and check them —
a document that teaches `composer guidelines` after the script was removed is
worse than no document.

**The map and the territory.** Compare every directory tree drawn in the
documents with the disk. A folder on disk that the tree omits is as much a
finding as one the tree invents. Do the same for lists: the stack, the
commands, the guards the README claims exist.

**Decisions the code took and nobody wrote down.** Read the code asking: *what
was decided here?* A new folder, a new layer, a new dependency, a new
convention for naming or error shape, a deviation from a rule with a reason in
a comment. If a competent newcomer could not predict it from `CLAUDE.md`, it
belongs there. Draft the sentence — in the document's own voice, which explains
*why* and not only *what*.

**Rules without guards, guards without rules.** For each rule that is
mechanically checkable, find the guard that pins it. A rule the guards do not
check is a rule that will be broken; propose the guard. Conversely, a guard
whose rule is no longer in the document is orphaned: one of the two is wrong.

Rules of method — how the work is split between agents, which skill to load
before a change, who starts this review — have no guard and need none. Do not
report them as rules without guards.

**Guards that cannot fail.** A guard that scans a list must assert the list is
not empty — a rule enforced over zero files passes forever.

Then break the rules on purpose, one break per *rule*, and watch each guard go
red before putting things back. This is the work of the break agents of
phase 4, one after another: give each a group of rules — by layer, or by guard
file — with their guards, the two paragraphs here and the test command. Each
returns which guard stayed green and with which variant, and leaves
`git status` as it found it. Start from the guards that changed recently if
the history singles some out; when it does not — a young repository, one big
commit — start from the rules that would cost most if they silently stopped
holding (layer direction, the single HTTP client, secrets in logs) and go as
far as the time allows.

**Break the rule the way a person would, not the way the guard expects.** The
literal form the pattern was written for always goes red, and proves nothing.
The variants are what find a blind guard: a route in double quotes where the
pattern looks for single ones, `static Foo get instance` where it looks for a
field, a measure in an inline style where it scans stylesheets, an import of
the folder the checker was told to exclude. A guard that is **narrower than its
rule** is one of the most valuable things this review can find — everyone
believes the rule is enforced.

**The folder above.** When there is a `CLAUDE.md` or README above the
component, the components it lists must be the folders on disk, and what it
says about this component must agree with the component's own documents.

**The copies.** `TECH-STACK.md` names exactly the manifest's direct dependencies, and each new
one says *why that one*, not only what it does.

**Generated artefacts.** Whatever the project generates and commits — an
OpenAPI spec, translations, a client, `.g.dart` files — must be what the
generator produces *now*. The checks agent runs the generator or its guard;
never hand-edit the output.

## Step 5 — The code

Read the code in scope with the matching rule files at hand, freshest first.
Look for, in roughly this order of cost:

- **Correctness.** Wrong conditions, unhandled empty or null cases, off-by-one
  in pagination, time and timezone assumptions, races between a check and a
  write, errors swallowed into a default that reads as a valid value.
- **Security.** Authorization missing or not scoped to the owner, input
  trusted where it should be validated, raw input in a query or in markup,
  secrets or personal data in a log line or in client storage, an internal
  shape exposed where an output shape should be, a permission or capability the
  release build lacks or has in excess.
- **Layer violations the guards do not catch.** Business rules in a controller,
  a widget or a query hook; data access from the UI; a wire format leaking past
  the mapper or resource; a hidden dependency taken from a global.
- **Performance traps**, only with evidence: a query inside a loop or a
  serializer, a missing index for a filter or sort, an unbounded list, an
  object rebuilt on every render or request that should be built once, a
  subscription that rebuilds every watcher at the rate of its fastest signal.
- **Tests.** Each *decision* — a branch, a validation, an authorization —
  has a test that would fail without it. Flag tests that assert a mock was
  called when an outcome was observable, tests whose fixture already satisfies
  the assertion, and defaults of the test environment that mask the behaviour
  under test.
- **Weight.** Code nobody calls yet, an abstraction with one implementation and
  no boundary behind it, a configuration option nobody asked for, orphans.
  Say what could be deleted.

### What only a whole-project review sees

A diff never shows these, and they are the reason to review everything rather
than the last few commits. Look for each across the inventory:

- **Two ways of doing one thing.** Validation inline here and in a Form Request
  there; one endpoint through a service, its sibling straight to the model; two
  error shapes; two naming schemes. Each was reasonable in its own commit. Name
  the majority, list the exceptions, and ask which one is the convention — then
  it becomes a sentence in `CLAUDE.md`.
- **Code nobody calls.** For each class, public method, route, config key,
  translation key and env variable, find a caller. Search before you claim:
  frameworks call things by convention (a policy, a listener, a command), and
  that is a caller too. In a **template or skeleton**, scaffolding without a
  caller can be the point — an example store, a helper the first real screen
  will need. Check whether the documents settle it; if they do not, raise it
  **once**, as a single decision with the list attached, not item by item.
- **Holes in the pairing.** Every project pairs things up; derive the pairs
  from `CLAUDE.md` and check each one across the inventory. On a back end: a
  route without a test, a model without a factory, a write without validation,
  a bound model without authorization, an endpoint missing from the generated
  spec. On a front end: a route constant without a route, a hook without a
  test, a token without its gallery entry, a DI stub without its override. On
  both: a rule without a guard, a locale missing a key, a message key nobody
  reads.
- **The same logic twice.** A rule copied into two places will be changed in
  one of them.
- **Drift from the architecture as a whole.** Draw the layers from the code —
  who imports whom — and lay it over the diagram in `CLAUDE.md`.

### Keep the report readable

A pattern that occurs in eight files is **one** finding with a list of eight
places, not eight findings. Rank by what it costs if left alone, not by how
many times it occurs.

Do not pad. Five findings that matter beat twenty that include the spacing.

## Step 6 — What you may fix

Without asking, because there is one right answer — and through one agent,
given the whole list, like every other change: re-running a generator (the
checks agent's job), the formatter on the files the fix touched, a path or
command in a document or a comment that was simply renamed, a missing
non-empty assertion in a guard, a repository script with a bug whose fix is
not a choice (a quoting error, a file name that changed).

Not without asking: anything that changes a rule, a guard's meaning, a public
contract or behaviour; deleting code, even code nobody calls; adding a
dependency. **Widening a guard to match its rule is in this list too**, however
obvious it looks: a wider guard can turn existing code red, and what to do with
that code is a decision. Present those with a recommendation.

After fixing, the checks agent runs the baseline again and returns the
comparison.

## The report

Write it in the language the project's README is written in. Lead with the
verdict; keep each finding to what was observed, where, and what you propose.

```markdown
# Revisione — <ambito, es. "tutto il progetto: 41 file in app/, routes/, tests/; esclusi vendor/ e lang/">

**Esito:** <una riga: a posto / N cose da decidere / M difetti>
**Controlli:** suite <esito> · formato <esito> · guardie <esito>  (prima → dopo)

## Da decidere
1. **<titolo>** — `file:riga`
   Osservato: …
   Proposta: … (e cosa cambia nel documento *e* nella guardia)

## Difetti
…stesso formato, dal piu' grave…

## Documenti
- Scaduto: …
- Punta a vuoto: …
- Deciso e non scritto: … → testo proposto

## Corretto in questa revisione
- …

## Coperto
- letto per intero: … · a campione: … · escluso: … (perche')
```

Omit a section that is empty rather than writing "nessuno".

A finding the user turns down is a decision too, and it should not come back
at the next review. If it was about how this project does things — "we keep
403, not 404", "this duplication is deliberate" — offer to write it as a
sentence in `CLAUDE.md`, with its reason: that is where the next review will
read it, and it is the only memory this skill has. Before raising a finding,
check the document does not already settle it.

Number the items **continuously across *Da decidere* and *Difetti*** — a
defect whose fix changes behaviour is both, and one sequence means a number
names one thing — and close the report by asking which
numbers to apply. The point of reporting first is that the answer can be
"applica 1 e 3, il 2 no": make that answer cheap to give. When the user picks,
hand each item to an implementer agent — in parallel only when they touch
different files — whose brief names the item, the component's `CLAUDE.md` and
`karpathy-guidelines`, and asks for the whole change: code, document, guard,
test, and the list of artefacts to regenerate. Then phase 6 runs as written
above: the checks agent regenerates and checks, the reviewer agent reads.
