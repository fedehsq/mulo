#!/usr/bin/env bash
#
# Coverage of the hand-written code.
#
#   tool/coverage.sh            reruns the suite and measures
#   tool/coverage.sh --reuse    rereads the lcov.info files without rerunning it
#
# Why not just `lcov --summary`: that number would be higher and say less. Two
# corrections, both needed to read it honestly.
#
# 1. Generated code leaves the count. It has high coverage because the tests
#    pass through it without ever aiming at it, and it has more lines than the
#    hand-written code: leaving it in raises the percentage while the real one
#    drops.
#
# 2. `lcov.info` contains only the files some test imported. A file nobody
#    imports does not appear, so it is not even in the denominator: it is the
#    easiest way to get a nice percentage by deleting tests. Here those files
#    are listed and counted as zero.
#
#    What is not imported is found **from the imports of `test/`**, not from
#    its absence from lcov as was done until 03/09/2026. The two look the same
#    and are not: a file with no executable lines — an enum, a class of
#    constants only — does not appear in lcov even when ten tests import it,
#    and ended up accused of being untested. The real number dropped, and the
#    list sent someone to write a test that is not needed.
set -euo pipefail
cd "$(dirname "$0")/.."

# The Flutter version is pinned in `.fvmrc`, and the suite must run with it:
# the goldens depend on the engine, and another SDK rewrites `pubspec.lock`.
# Without fvm installed it falls back to the `flutter` on the PATH, which is
# better than nothing but not the same — see *Testing* in CLAUDE.md.
if [[ -f .fvmrc ]] && command -v fvm >/dev/null 2>&1; then
  flutter_cmd=(fvm flutter)
else
  flutter_cmd=(flutter)
fi

if [[ -f .fvmrc ]] && command -v fvm >/dev/null 2>&1; then
  dart_cmd=(fvm dart)
else
  dart_cmd=(dart)
fi

# Nine suites: those of the two apps and of what they share; those of the
# engine client, the MCP server and the home sharing client, which are pure
# Dart and run with `dart test`; and those of the engine plugin, the preview
# player and the TV's Media3 player, which are Flutter. Each measures its own code: `flutter test`
# writes to its lcov only the files of the package it starts from.
if [[ "${1:-}" != "--reuse" ]]; then
  (cd apps/mulo && "${flutter_cmd[@]}" test --coverage)
  (cd apps/shared && "${flutter_cmd[@]}" test --coverage)
  (cd apps/tv && "${flutter_cmd[@]}" test --coverage)
  (cd packages/amule_api && "${dart_cmd[@]}" test --coverage-path=coverage/lcov.info)
  (cd packages/amule_engine && "${flutter_cmd[@]}" test --coverage)
  (cd packages/amule_player && "${flutter_cmd[@]}" test --coverage)
  (cd packages/amule_player_media3 && "${flutter_cmd[@]}" test --coverage)
  (cd packages/amule_mcp && "${dart_cmd[@]}" test --coverage-path=coverage/lcov.info)
  (cd packages/amule_lan && "${dart_cmd[@]}" test --coverage-path=coverage/lcov.info)
fi

python3 - <<'PY'
import collections, os, pathlib

# Generated, not written: out of the count.
#
# This list lives in four places that do not look at each other: here,
# `tool/format.sh`, `apps/mulo/test/architecture_test.dart` (`handwritten`) and
# `apps/mulo/build.yaml` (`sources.exclude`). A new generator is added to all
# four.
# `analysis_options.yaml` is not among them: the analyzer reads generated code
# too, on purpose.
# The apps and what they share, by package name, relative to the root: their
# layers sit under `lib/`, with no `src/`.
APPS = {
    'mule': 'apps/mulo/',
    'mulo_shared': 'apps/shared/',
    'mulo_tv': 'apps/tv/',
}

# The engine packages, by name: the name is that of the `package:<name>/`
# imports, the value the folder.
PACKAGES = {
    'amule_api': 'packages/amule_api/',
    'amule_engine': 'packages/amule_engine/',
    'amule_player': 'packages/amule_player/',
    'amule_player_media3': 'packages/amule_player_media3/',
    'amule_mcp': 'packages/amule_mcp/',
    'amule_lan': 'packages/amule_lan/',
}

def handwritten(path: str) -> bool:
    for package in PACKAGES.values():
        if path.startswith(package + 'lib/'):
            return (
                # Also covers `src/api/*.g.dart` and `src/bridges/*.g.dart`:
                # the retrofit interface and the DTOs beside them are
                # hand-written, and counted; pigeon's output is not.
                not path.endswith('.g.dart')
                # The test helpers the package exports: they are test
                # support, like `test/support/`, and are not measured.
                and not path.startswith(package + 'lib/src/testing/')
                and path != package + 'lib/testing.dart'
            )
    for app in APPS.values():
        if path.startswith(app + 'lib/'):
            return (
                not path.endswith('.g.dart')
                and not path.startswith(app + 'lib/l10n/generated/')
                # `mulo_shared`'s test helpers, like the packages'.
                and not path.startswith(app + 'lib/testing/')
                and path != app + 'lib/testing.dart'
            )
    return False

seen, current = {}, None
root = os.getcwd() + '/'
# With the folder each lcov's paths are relative to.
for lcov, base in ((pathlib.Path(tree + 'coverage/lcov.info'), tree)
                   for tree in (*APPS.values(), *PACKAGES.values())):
    if not lcov.exists():
        raise SystemExit(f'{lcov} is missing: run without --reuse')
    for line in lcov.read_text().splitlines():
        if line.startswith('SF:'):
            # `dart test` writes absolute paths, `flutter test` paths relative
            # to the package it starts from.
            path = line[3:]
            current = path.removeprefix(root) if path.startswith('/') else base + path
            seen.setdefault(current, [0, 0])
        elif line.startswith('DA:') and current:
            _, count = line[3:].split(',')
            seen[current][1] += 1
            if int(count) > 0:
                seen[current][0] += 1

measured = {p: v for p, v in seen.items() if handwritten(p)}

def imported_by(path: pathlib.Path):
    """The files of this project that `path` pulls in."""
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line.startswith(('import ', 'export ', 'part ')):
            continue
        opening = line.find("'")
        closing = line.find("'", opening + 1)
        if opening < 0 or closing < 0:
            continue
        target = line[opening + 1:closing]
        if target.startswith('package:') and \
                target[len('package:'):].split('/')[0] in APPS:
            name, _, rest = target[len('package:'):].partition('/')
            yield APPS[name] + 'lib/' + rest
        elif target.startswith('package:') and \
                target[len('package:'):].split('/')[0] in PACKAGES:
            name, _, rest = target[len('package:'):].partition('/')
            yield PACKAGES[name] + 'lib/' + rest
        elif not target.startswith(('package:', 'dart:')):
            # Relative to the file that writes it, not to the root.
            yield os.path.normpath(os.path.join(str(path.parent), target))

# What the suite really compiles, following the imports down from `test/`.
reached = set()
queue = [p for tree in (*APPS.values(), *PACKAGES.values())
         for p in pathlib.Path(tree + 'test').rglob('*.dart')]
while queue:
    for target in imported_by(queue.pop()):
        if target not in reached and pathlib.Path(target).is_file():
            reached.add(target)
            queue.append(pathlib.Path(target))

# The files no test reaches: they do not enter the denominator by themselves.
on_disk = {
    str(p)
    for tree in (*(app + 'lib' for app in APPS.values()),
                 *(package + 'lib' for package in PACKAGES.values()))
    for p in pathlib.Path(tree).rglob('*.dart')
    if handwritten(str(p))
}
invisible = sorted(on_disk - reached)

def code_lines(path: str) -> int:
    return sum(
        1 for line in pathlib.Path(path).read_text().splitlines()
        if line.strip() and not line.strip().startswith('//')
    )

hit = sum(h for h, _ in measured.values())
total = sum(t for _, t in measured.values())
unreached = sum(code_lines(f) for f in invisible)

print()
print(f'  Measured   {hit}/{total} lines   {100 * hit / total:.1f}%')
print(f'  Real       {hit}/{total + unreached} lines   '
      f'{100 * hit / (total + unreached):.1f}%   '
      f'(with the {len(invisible)} files no test imports counted as zero)')
print()

by_dir = collections.defaultdict(lambda: [0, 0])
for path, (h, t) in measured.items():
    package = next((n for n, d in PACKAGES.items() if path.startswith(d)), None)
    if package:
        # `packages/<name>/lib/src/<layer>/...` -> `<name>/<layer>`.
        parts = path[len(PACKAGES[package] + 'lib/'):].removeprefix('src/').split('/')
        key = f'{package}/{parts[0]}' if len(parts) > 1 else f'{package} (root)'
    else:
        app = next(d for d in APPS.values() if path.startswith(d))
        parts = path.removeprefix(app).split('/')
        key = (f'{app}{"/".join(parts[:2])}' if len(parts) > 2
               else f'{app}lib (root)')
    by_dir[key][0] += h
    by_dir[key][1] += t

for name, (h, t) in sorted(by_dir.items(), key=lambda kv: kv[1][0] / kv[1][1]):
    ratio = h / t
    print(f'  {100 * ratio:5.1f}%  {"#" * round(20 * ratio):<20}  {h:>4}/{t:<4}  {name}')

if invisible:
    print()
    print(f'  No test imports them ({unreached} lines):')
    for path in invisible:
        print(f'      {path}')
print()
PY
