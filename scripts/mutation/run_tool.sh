#!/usr/bin/env bash
# Runs the mutation tool of LANGUAGE in the current directory, behind the words of COMMAND_PREFIX. MODE `full` mutates
# the whole code base; MODE `diff` mutates what changed since BASE_REF (rust and go) or lets the tool's incremental mode
# re-test what changed since the restored state (python and typescript). Files that the tool writes outside the
# working directory go to OUTPUT_DIR.
#
# Exits 0 when the tool completed, whether or not mutants survived, and with the tool's status otherwise.
set -euo pipefail

readonly STRYKER_INCREMENTAL_FILE=reports/stryker-incremental.json

case "$MODE" in
  full | diff) ;;
  *)
    echo "::error::mode must be full or diff, not '$MODE'"
    exit 1
    ;;
esac

# Split on whitespace only: the prefix is a list of words, not a shell command.
read -ra prefix <<<"$COMMAND_PREFIX"

status=0
case "$LANGUAGE" in
  python)
    "${prefix[@]}" mutmut run || status=$?
    ;;
  typescript)
    "${prefix[@]}" stryker run --incremental --incrementalFile "$STRYKER_INCREMENTAL_FILE" || status=$?
    ;;
  go)
    diff_args=()
    [[ $MODE == diff ]] && diff_args=(--diff "$BASE_REF")
    "${prefix[@]}" gremlins unleash --output "$OUTPUT_DIR/gremlins.json" "${diff_args[@]}" || status=$?
    ;;
  rust)
    diff_args=()
    if [[ $MODE == diff ]]; then
      git diff --relative "$BASE_REF" HEAD >"$OUTPUT_DIR/pr.diff"
      diff_args=(--in-diff "$OUTPUT_DIR/pr.diff")
    fi
    "${prefix[@]}" cargo mutants "${diff_args[@]}" || status=$?
    # cargo mutants exits 2 when mutants were missed and 3 when tests timed out: both are results.
    if ((status == 2 || status == 3)); then
      status=0
    fi
    ;;
  *)
    echo "::error::language must be python, rust, go or typescript, not '$LANGUAGE'"
    exit 1
    ;;
esac

exit "$status"
