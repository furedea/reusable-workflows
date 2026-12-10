#!/usr/bin/env bash
# Runs the mutation tool of LANGUAGE in the current directory, behind the words of COMMAND_PREFIX. MODE `full` mutates
# the whole code base; MODE `diff` mutates what changed since BASE_REF (rust and go) or lets the tool's incremental mode
# re-test what changed since the restored state (python and typescript). Files that the tool writes outside the
# working directory go to OUTPUT_DIR.
#
# Exits 0 when the tool completed, whether or not mutants survived, and with the tool's status otherwise.
set -euo pipefail

readonly STRYKER_INCREMENTAL_FILE=reports/stryker-incremental.json

# The nearest directory at or above the current one, within the repository, whose Cargo.toml declares a workspace, or
# the current directory. cargo-mutants reads the paths of --in-diff relative to the workspace root.
function cargo_workspace_root() {
  local _top _dir=$PWD
  _top=$(git rev-parse --show-toplevel)
  while true; do
    if grep -qs '^\[workspace\]' "$_dir/Cargo.toml"; then
      echo "$_dir"
      return
    fi
    [[ $_dir != "$_top" && $_dir != / ]] || break
    _dir=$(dirname "$_dir")
  done
  echo "$PWD"
}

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
      git -C "$(cargo_workspace_root)" diff --relative "$BASE_REF" HEAD >"$OUTPUT_DIR/pr.diff"
      diff_args=(--in-diff "$OUTPUT_DIR/pr.diff")
    fi
    # mutants.out would otherwise go to the root of the Cargo workspace, which can be above the working directory.
    "${prefix[@]}" cargo mutants --output "$OUTPUT_DIR" "${diff_args[@]}" || status=$?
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
