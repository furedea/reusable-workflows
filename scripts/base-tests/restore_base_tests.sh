#!/usr/bin/env bash
# Puts the tests of the base commit into the pull request's checkout, so that the test command runs the tests that the
# base branch has. TEST_PATHS holds one repository-relative path per line and BASE_SHA the base commit. The pull
# request's version of every path goes first, so a test file that only the pull request adds or renames stays out of
# the run, and a path that the base commit does not have is removed with a warning.
set -euo pipefail

fail() {
  echo "::error::$*"
  exit 1
}

# A path must be repository-relative and canonical: rm -rf removes it and git resolves it against the repository root,
# so an absolute path or a `.` or `..` component would reach outside this repository's test files.
validate_path() {
  local _path=$1
  [[ $_path != /* ]] || fail "test path '$_path' must be relative to the repository root, not absolute"
  [[ $_path != *//* ]] || fail "test path '$_path' must not hold //"
  [[ /$_path/ != */./* ]] || fail "test path '$_path' must not hold a . component"
  [[ /$_path/ != */../* ]] || fail "test path '$_path' must not hold a .. component"
  [[ $_path != .git && $_path != .git/* ]] || fail "test path '$_path' must not name the .git directory"
}

# rm -rf and git checkout would follow a symlinked directory above the path, which the pull request controls, and write
# outside it.
validate_no_symlink_above() {
  local _path=$1 _prefix='' _part
  local -a _parts=()
  IFS=/ read -ra _parts <<<"$_path"
  for _part in "${_parts[@]:0:${#_parts[@]}-1}"; do
    _prefix+=${_prefix:+/}$_part
    [[ ! -L $_prefix ]] || fail "test path '$_path' passes through the symlink '$_prefix'"
  done
}

if [[ -z ${BASE_SHA:-} ]]; then
  fail "BASE_SHA is empty: only a pull_request event has the base commit whose tests the check runs"
fi
# Every commit id of GitHub is a full SHA-1: the shape keeps the value out of git's option and revision syntax.
if [[ $BASE_SHA != [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f] ]]; then
  fail "BASE_SHA '$BASE_SHA' is not a full commit SHA"
fi

cd "$(git rev-parse --show-toplevel)" || fail "the checkout is not a git repository"
# A base branch that was force-pushed after the event left no such commit: fail instead of checking other tests.
if ! git rev-parse --verify --quiet "$BASE_SHA^{commit}" >/dev/null; then
  fail "the base commit $BASE_SHA is not in the checkout: push again or rerun the checks"
fi

paths=()
while IFS= read -r _line; do
  # One path per line. A trailing / is the same directory, and the documented default carries one.
  while [[ $_line == */ ]]; do
    _line=${_line%/}
  done
  [[ -n $_line ]] || continue
  validate_path "$_line"
  validate_no_symlink_above "$_line"
  paths+=("$_line")
done < <(printf '%s\n' "${TEST_PATHS:-}")

((${#paths[@]} > 0)) || fail "test-paths names no test file or directory"

restored=0
for _path in "${paths[@]}"; do
  rm -rf -- "$_path"
  if ! git cat-file -e "$BASE_SHA:$_path" 2>/dev/null; then
    echo "::warning::the base commit $BASE_SHA has no '$_path': the test command runs without the pull request's '$_path'"
    continue
  fi
  # --literal-pathspecs: a test directory can hold glob characters, as the tests/[id] of a Next.js project does.
  git --literal-pathspecs checkout --quiet "$BASE_SHA" -- "$_path"
  echo "Restored '$_path' from the base commit $BASE_SHA."
  restored=$((restored + 1))
done

if ((${#paths[@]} > restored)); then
  echo "The base commit has none of the other test paths; they stay out of the run."
fi
if ((restored == 0)); then
  fail "the base commit $BASE_SHA has none of the test paths ($(printf '%s ' "${paths[@]}")): check the test-paths input"
fi
