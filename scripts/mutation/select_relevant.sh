#!/usr/bin/env bash
# Keeps, from the result of an incremental run (the output of collect_undetected.sh), the undetected mutants that a pull
# request is responsible for: those in the files it changes, and those whose status the weekly baseline does not have
# for the same mutant, which a change of tests alone can cause. The incremental run carries over the baseline's results
# for the code it did not re-test, so the other undetected mutants are only counted, in `omitted`.
#
# Usage: select_relevant.sh <result.json> <changed-files.txt> [<baseline.json>]
set -euo pipefail

readonly RESULT=$1
readonly CHANGED_FILES=$2
readonly BASELINE=${3:-}

# A file, not an argument: a baseline can exceed the size limit of one argument.
baseline_args=(--slurpfile baseline /dev/null)
if [[ -n $BASELINE ]]; then
  baseline_args=(--slurpfile baseline "$BASELINE")
fi

# shellcheck disable=SC2016 # jq variables, not shell ones
jq -c --rawfile changed "$CHANGED_FILES" "${baseline_args[@]}" '
  ($changed | split("\n") | map(select(. != ""))) as $changed_files
  | ($baseline | length > 0) as $has_baseline
  | (if $has_baseline then $baseline[0].undetected else [] end) as $known
  | def relevant: (.file | IN($changed_files[])) or ($has_baseline and (IN($known[]) | not));
  .omitted = ([.undetected[] | select(relevant | not)] | length)
  | .undetected |= map(select(relevant))' "$RESULT"
