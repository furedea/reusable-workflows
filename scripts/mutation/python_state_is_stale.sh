#!/usr/bin/env bash
# Reads a pull request's `git diff --name-status` on stdin and exits 0 when mutmut's restored state cannot be reused, 1
# when it can. mutmut 3 re-tests what its per-function hashes see change, but keeps its cached results when a test file
# is deleted, and by default (`on_dependency_change = "warn"`) when conftest.py or a non-Python file changes. The files
# that mutmut itself ignores in that check, such as documentation, keep the state.
set -euo pipefail

function is_ignored_by_mutmut() {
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

while IFS=$'\t' read -r change path _; do
  [[ -n $change ]] || continue
  case "$change" in
    D* | R*) exit 0 ;;
  esac
  if [[ ${path##*/} == conftest.py ]] || { [[ $path != *.py ]] && ! is_ignored_by_mutmut "$path"; }; then
    exit 0
  fi
done
exit 1
