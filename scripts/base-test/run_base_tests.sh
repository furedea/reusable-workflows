#!/usr/bin/env bash
# Runs the caller's test command behind the words of COMMAND_PREFIX, in the current directory. Both are lists of words
# split on whitespace only, never a shell command, so a value of the caller cannot become shell syntax.
set -euo pipefail

if [[ ${TEST_COMMAND:-} == *$'\n'* || ${COMMAND_PREFIX:-} == *$'\n'* ]]; then
  echo "::error::test-command and command-prefix must be one line: they are lists of words, not shell commands"
  exit 1
fi

read -ra prefix <<<"${COMMAND_PREFIX:-}"
read -ra command <<<"${TEST_COMMAND:-}"

if ((${#command[@]} == 0)); then
  echo "::error::test-command must name the command that runs the tests"
  exit 1
fi

status=0
"${prefix[@]}" "${command[@]}" || status=$?

if ((status != 0)); then
  echo "::error::The test command exited with status $status on the tests of the base commit: this pull request deletes, relaxes or changes behaviour that those tests check. Restore the tests, or leave the behaviour change to a manual review."
fi

exit "$status"
