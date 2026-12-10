#!/usr/bin/env bash
# Runs the mutation tool of LANGUAGE in the current directory, behind the words of COMMAND_PREFIX. MODE `full` mutates
# the whole code base. MODE `diff` mutates only what changed since BASE_REF, from a clean state: the changed lines
# (rust and go) or the changed source files (python and typescript), and lists the changed files that remain in
# OUTPUT_DIR/changed.txt. Files that the tool writes outside the working directory go to OUTPUT_DIR.
#
# Exits 0 when the tool completed, whether or not mutants survived, and with the tool's status otherwise.
set -euo pipefail

readonly STRYKER_INCREMENTAL_FILE=reports/stryker-incremental.json
# What mutmut 3 says when none of the given patterns names a mutant, as when the changed files have nothing to mutate.
readonly MUTMUT_NO_MATCH='Filtered for specific mutants, but nothing matches'

# git without quoting the paths that hold non-ASCII or special characters.
function git_unquoted() {
  git -c core.quotePath=false "$@"
}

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

# mutmut's name patterns for the mutants of the changed Python files other than tests. mutmut names a mutant after its
# module: the path without `.py`, with `/` as `.`, without a leading `src.` and without `.__init__`.
function mutmut_patterns() {
  local _path _module
  while IFS= read -r _path; do
    case "${_path##*/}" in
      *.py) ;;
      *) continue ;;
    esac
    case "${_path##*/}" in
      test_*.py | *_test.py | conftest.py) continue ;;
    esac
    _module=${_path%.py}
    _module=${_module//\//.}
    _module=${_module#src.}
    _module=${_module%.__init__}
    printf '%s\n' "$_module.x_*" "$_module.xǁ*"
  done <"$OUTPUT_DIR/changed.txt"
}

# The changed TypeScript and JavaScript files other than tests, test helpers, declarations and config files, as one
# comma-separated list for Stryker's --mutate, with glob characters escaped.
function stryker_mutate_list() {
  local _path _files=()
  while IFS= read -r _path; do
    case "/$_path" in
      */test/* | */tests/* | */__tests__/*) continue ;;
    esac
    case "${_path##*/}" in
      *.test.* | *.spec.* | *.d.ts | *.config.*) continue ;;
      *.ts | *.tsx | *.mts | *.cts | *.js | *.jsx | *.mjs | *.cjs) ;;
      *) continue ;;
    esac
    # shellcheck disable=SC2001 # `&` in the replacement of ${var//...} needs bash 5.2; sed escapes the same everywhere
    _files+=("$(sed 's/[][*?{}()!+@,]/\\&/g' <<<"$_path")")
  done <"$OUTPUT_DIR/changed.txt"
  (
    IFS=,
    echo "${_files[*]}"
  )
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

if [[ $MODE == diff ]]; then
  git_unquoted diff --name-only --diff-filter=d --relative "$BASE_REF" HEAD >"$OUTPUT_DIR/changed.txt"
fi

status=0
case "$LANGUAGE" in
  python)
    patterns=()
    if [[ $MODE == diff ]]; then
      mapfile -t patterns < <(mutmut_patterns)
      if ((${#patterns[@]} == 0)); then
        echo "No changed Python source file to mutate."
        exit 0
      fi
    fi
    "${prefix[@]}" mutmut run "${patterns[@]}" 2>&1 | tee "$OUTPUT_DIR/mutmut.log" || status=${PIPESTATUS[0]}
    if ((status != 0)) && ((${#patterns[@]} > 0)) && grep -qF "$MUTMUT_NO_MATCH" "$OUTPUT_DIR/mutmut.log"; then
      status=0
    fi
    ;;
  typescript)
    mutate_args=()
    if [[ $MODE == diff ]]; then
      mutate_list=$(stryker_mutate_list)
      if [[ -z $mutate_list ]]; then
        echo "No changed TypeScript or JavaScript source file to mutate."
        exit 0
      fi
      mutate_args=(--mutate "$mutate_list")
    fi
    "${prefix[@]}" stryker run --incremental --incrementalFile "$STRYKER_INCREMENTAL_FILE" "${mutate_args[@]}" ||
      status=$?
    ;;
  go)
    diff_args=()
    [[ $MODE == diff ]] && diff_args=(--diff "$BASE_REF")
    "${prefix[@]}" gremlins unleash --output "$OUTPUT_DIR/gremlins.json" "${diff_args[@]}" || status=$?
    ;;
  rust)
    diff_args=()
    if [[ $MODE == diff ]]; then
      git_unquoted -C "$(cargo_workspace_root)" diff --relative "$BASE_REF" HEAD >"$OUTPUT_DIR/pr.diff"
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
