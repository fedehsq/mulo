#!/usr/bin/env bash
#
# Formats the hand-written code.
#
#   tool/format.sh            reformats the files
#   tool/format.sh --check    touches nothing, exits 1 if something is off
#
# The engine packages (`packages/amule_api/` and `packages/amule_engine/`), the
# preview player (`packages/amule_player/`) and the TV's Media3 player
# (`packages/amule_player_media3/`), the MCP server
# (`packages/amule_mcp/`) and the home sharing client (`packages/amule_lan/`)
# are hand-written code like `apps/mulo/lib/`, and are formatted with it; so
# are the TV app (`apps/tv/`) and what the two apps share (`apps/shared/`).
#
# Why not just `dart format .`: that command also rewrites the generated
# files — pigeon's output, `apps/mulo/lib/l10n/generated/`, every `*.g.dart` —
# which the repository tracks and which the generator will rewrite its own way
# on the next run. The result is a diff that starts over at every
# `build_runner` and buries the real change under hundreds of reindented
# lines. It is the same reason CLAUDE.md forbids running the formatter over
# the tree.
#
# The `--check` variant is the one CI runs, and it is the half that matters: a
# rule nobody runs is just a written rule, and formatting drifts in a score of
# files before anyone notices.
set -euo pipefail
cd "$(dirname "$0")/.."

# The list of generated files lives in four places that do not look at each
# other: here, `tool/coverage.sh`, `apps/mulo/test/architecture_test.dart`
# (`handwritten`) and `apps/mulo/build.yaml` (`sources.exclude`). A new
# generator is added to all four. `analysis_options.yaml` is not among them:
# the analyzer reads generated code too, on purpose.
# A loop and not `mapfile`: `mapfile` is bash 4, and macOS's /bin/bash is 3.2.
files=()
while IFS= read -r f; do files+=("$f"); done < <(
  find apps/mulo/lib apps/mulo/test apps/shared/lib apps/shared/test \
    apps/tv/lib apps/tv/test tool packages/amule_api/lib packages/amule_api/test \
    packages/amule_api/example \
    packages/amule_engine/lib packages/amule_engine/test \
    packages/amule_engine/bin packages/amule_engine/example/lib \
    packages/amule_player/lib packages/amule_player/test \
    packages/amule_player/example/lib \
    packages/amule_player_media3/lib packages/amule_player_media3/test \
    packages/amule_player_media3/example/lib \
    packages/amule_mcp/lib packages/amule_mcp/test packages/amule_mcp/bin \
    packages/amule_lan/lib packages/amule_lan/test \
    -name '*.dart' \
    ! -name '*.g.dart' \
    ! -path 'apps/*/lib/l10n/generated/*'
)

# The `dart` of the version pinned in `.fvmrc`, when fvm is there: the
# formatter changes style from one version to the next, and the one on the PATH
# would reformat files nobody touched.
if [[ -f .fvmrc ]] && command -v fvm >/dev/null 2>&1; then
  dart_cmd=(fvm dart)
else
  dart_cmd=(dart)
fi

if [[ "${1:-}" == "--check" ]]; then
  "${dart_cmd[@]}" format --output=none --set-exit-if-changed "${files[@]}"
else
  "${dart_cmd[@]}" format "${files[@]}"
fi
