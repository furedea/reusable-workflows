#!/usr/bin/env bash
# Reads a pull request's `git diff --name-status` on stdin and exits 0 when the restored state of the incremental tool
# of LANGUAGE (python or typescript) cannot be reused, 1 when it can.
#
# Both tools re-test what changed in the source files and in the files that hold tests, and neither sees a change to a
# helper module of the tests or to a file that is not code (a snapshot, a fixture, the lock file, a config file). mutmut 3
# also keeps the kills of a deleted test and, by default (`on_dependency_change = "warn"`), its results after a change
# to conftest.py. Documentation, which mutmut itself ignores in that check, keeps the state.
set -euo pipefail

function is_documentation() {
  local _path=$1
  case "$_path" in
    docs/* | doc/*) return 0 ;;
  esac
  case "${_path##*/}" in
    *.md | *.rst | LICENSE* | COPYING* | NOTICE* | AUTHORS* | CHANGELOG* | CHANGES* | .gitignore | .gitattributes | \
      .editorconfig | .pre-commit-config.yaml)
      return 0
      ;;
  esac
  return 1
}

function is_code() {
  case "$LANGUAGE:$1" in
    python:*.py) return 0 ;;
    typescript:*.ts | typescript:*.tsx | typescript:*.mts | typescript:*.cts | typescript:*.js | typescript:*.jsx | \
      typescript:*.mjs | typescript:*.cjs)
      return 0
      ;;
  esac
  return 1
}

function is_in_test_directory() {
  [[ $1 == tests/* || $1 == test/* || $1 == __tests__/* || $1 == */tests/* || $1 == */test/* || $1 == */__tests__/* ]]
}

function is_test_file() {
  case "$LANGUAGE:${1##*/}" in
    python:test_*.py | python:*_test.py) return 0 ;;
    typescript:*.test.* | typescript:*.spec.*) return 0 ;;
  esac
  return 1
}

# A code file whose change the tool sees in neither the sources nor the tests.
function is_untracked_code() {
  local _path=$1
  [[ $LANGUAGE == python && ${_path##*/} == conftest.py ]] && return 0
  is_in_test_directory "$_path" && ! is_test_file "$_path"
}

case "$LANGUAGE" in
  python | typescript) ;;
  *)
    echo "::error::language must be python or typescript, not '$LANGUAGE'" >&2
    exit 2
    ;;
esac

while IFS=$'\t' read -r change path _; do
  [[ -n $change ]] || continue
  if [[ $LANGUAGE == python && $change == [DR]* ]]; then
    exit 0
  fi
  if is_code "$path"; then
    is_untracked_code "$path" && exit 0
  elif ! is_documentation "$path"; then
    exit 0
  fi
done
exit 1
