#!/usr/bin/env bash
# Reads the result files of the mutation tool of LANGUAGE in the current directory (cargo-mutants' and gremlins' in
# OUTPUT_DIR) and prints one JSON object in the same shape for every tool:
#
#   {"counts": [{"status", "count"}], "undetected": [{"file", "line", "column", "mutant", "status"}]}
#
# Given a file that lists changed files, one path per line, python, go and typescript count and list only the mutants
# in those files (a diff run of mutmut leaves the other mutants unchecked); cargo-mutants' diff run is limited already.
#
# Usage: collect_undetected.sh [<changed-files.txt>]
#
# `counts` uses the tool's own status names; `undetected` lists the mutants that no test detected (survived, missed,
# lived, or not covered by any test), sorted by position. Without a result file both lists are empty in MODE diff, where
# an empty diff tests no mutant, and the script fails in MODE full, where it means that the tool did not run as expected.
set -euo pipefail

readonly EMPTY_RESULT='{"counts":[],"undetected":[]}'
if [[ -n ${1:-} ]]; then
  ONLY_FILES=$(jq -R -s -c 'split("\n") | map(select(. != ""))' "$1")
else
  ONLY_FILES=null
fi
readonly ONLY_FILES

function report_no_result() {
  if [[ $MODE == full ]]; then
    echo "::error::The mutation tool left no result at $1 in $PWD" >&2
    exit 1
  fi
  echo "$EMPTY_RESULT"
}

# The sorted shape shared by every tool, from an array of {file, line, column, mutant, status} for every mutant.
# shellcheck disable=SC2016 # jq variables, not shell ones
readonly SHAPE='def shape($undetected_statuses):
  (if $only == null then . else map(select(.file | IN($only[]))) end)
  | {
    counts: (group_by(.status) | map({status: .[0].status, count: length})),
    undetected: (map(select(.status | IN($undetected_statuses[])))
      | map(.mutant |= gsub("\\s*\n\\s*"; " "))
      | sort_by(.file, .line, .column, .mutant))
  };'

function collect_rust() {
  local _dir="$OUTPUT_DIR/mutants.out"
  [[ -f $_dir/outcomes.json ]] || {
    report_no_result "$_dir/outcomes.json"
    return
  }
  # missed.txt has one "<file>:<line>:<column>: <mutant>" per line.
  jq -n -c --slurpfile outcomes "$_dir/outcomes.json" --rawfile missed "$_dir/missed.txt" '
    {
      counts: [$outcomes[0] | {caught, missed, timeout, unviable} | to_entries[] | {status: .key, count: .value}],
      undetected: [$missed | split("\n")[] | select(. != "")
        | capture("^(?<file>[^:]+):(?<line>[0-9]+):(?<column>[0-9]+): (?<mutant>.*)$")
        | {file, line: (.line | tonumber), column: (.column | tonumber), mutant, status: "missed"}]
    }'
}

function collect_go() {
  local _report="$OUTPUT_DIR/gremlins.json"
  [[ -f $_report ]] || {
    report_no_result "$_report"
    return
  }
  jq -c --argjson only "$ONLY_FILES" "$SHAPE"'
    [.files[] | .file_name as $file | .mutations[]
      | {file: $file, line, column, mutant: .type, status}]
    | shape(["LIVED", "NOT COVERED"])' "$_report"
}

# mutmut 3 keeps one mutants/<source path>.meta per source file. Its exit codes map to statuses as mutmut's
# `status_by_exit_code` does; the source span is [start line, start column (0-based), end line, end column].
function collect_python() {
  local -a _metas
  mapfile -t _metas < <(find mutants -name '*.meta' -type f 2>/dev/null | sort)
  ((${#_metas[@]} > 0)) || {
    report_no_result "mutants/**/*.meta"
    return
  }
  jq -n -c --argjson only "$ONLY_FILES" "$SHAPE"'
    def status:
      if . == 1 or . == 3 then "killed"
      elif . == 0 then "survived"
      elif . == 5 or . == 33 then "no tests"
      elif . == null then "not checked"
      elif . == 34 then "skipped"
      elif . == 2 then "check was interrupted by user"
      elif . == 37 then "caught by type check"
      elif IN(36, 24, -24, 152, 255) then "timeout"
      elif IN(-11, -9) then "segfault"
      else "suspicious" end;
    [inputs | input_filename as $meta | ($meta | sub("^mutants/"; "") | sub("\\.meta$"; "")) as $file
      | .source_span_by_key as $spans
      | .exit_code_by_key | to_entries[]
      | {file: $file, line: ($spans[.key][0] // 0), column: (($spans[.key][1] // -1) + 1), mutant: .key,
        status: (.value | status)}]
    | shape(["survived", "no tests"])' "${_metas[@]}"
}

function collect_typescript() {
  local _report=reports/stryker-incremental.json
  [[ -f $_report ]] || {
    report_no_result "$_report"
    return
  }
  jq -c --argjson only "$ONLY_FILES" "$SHAPE"'
    [.files | to_entries[] | .key as $file | .value.mutants[]
      | {file: $file, line: .location.start.line, column: .location.start.column,
        mutant: "\(.mutatorName): \(.replacement // "")", status}]
    | shape(["Survived", "NoCoverage"])' "$_report"
}

case "$LANGUAGE" in
  python) collect_python ;;
  rust) collect_rust ;;
  go) collect_go ;;
  typescript) collect_typescript ;;
  *)
    echo "::error::language must be python, rust, go or typescript, not '$LANGUAGE'"
    exit 1
    ;;
esac
