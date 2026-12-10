#!/usr/bin/env bats
# Tests of scripts/mutation/render_report.sh, which renders the body of the weekly Issue and of the pull request comment.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

setup() {
  cd "$BATS_TEST_TMPDIR" || return
  jq -n '{counts: [{status: "killed", count: 3}, {status: "survived", count: 1}],
    undetected: [{file: "src/a.py", line: 2, column: 15, mutant: "a.x_f__mutmut_1", status: "survived"}]}' >result.json
}

render() {
  MODE=$1 LANGUAGE=$2 WORKING_DIRECTORY=. TOOL_STATUS=${TOOL_STATUS:-0} RUN_URL=https://example.com/run \
    MARKER='<!-- mutation-marker -->' BASELINE=${BASELINE:-} run bash "$SCRIPTS_DIR/render_report.sh" result.json
}

with_undetected() {
  jq --argjson n "$1" --arg mutant "$2" \
    '.undetected = [range($n) | {file: "src/a.ts", line: (. + 1), column: 1, mutant: $mutant, status: "Survived"}]' \
    result.json >tmp.json && mv tmp.json result.json
}

# ============================================================
# Common
# ============================================================

@test "the body starts with the marker" {
  render full python
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = '<!-- mutation-marker -->' ]
}

@test "every undetected mutant is listed with its position and status in a code block" {
  render full python
  [[ $output == *$'```text\nsrc/a.py:2:15 a.x_f__mutmut_1 (survived)\n```'* ]]
}

@test "the counts of the run are a table" {
  render full python
  [[ $output == *"| killed | 3 |"* && $output == *"| survived | 1 |"* ]]
}

@test "a run without undetected mutants says so" {
  with_undetected 0 m
  render full python
  [[ $output == *"No undetected mutants."* ]]
  [[ $output != *'```'* ]]
}

@test "a failed tool run is reported with the tool and its status" {
  TOOL_STATUS=4 render full rust
  [[ $output == *"cargo-mutants exited with status 4"* ]]
}

@test "a completed run has no failure warning" {
  render full rust
  [[ $output != *"exited with status"* ]]
}

@test "the list stops at 200 mutants and counts the rest" {
  with_undetected 205 m
  render full typescript
  [[ $output == *"src/a.ts:200:1 m (Survived)"* ]]
  [[ $output != *"src/a.ts:201:1"* ]]
  [[ $output == *"and 5 more"* ]]
}

@test "a long mutant is cut to 120 characters" {
  with_undetected 1 "$(printf 'x%.0s' {1..300})"
  render full typescript
  [[ $output == *"src/a.ts:1:1 $(printf 'x%.0s' {1..120})… (Survived)"* ]]
  [[ $output != *"$(printf 'x%.0s' {1..121})"* ]]
}

@test "the body stays under GitHub's limit of 65536 characters with 200 long mutants in long paths" {
  with_undetected 205 "$(printf 'x%.0s' {1..300})"
  jq --arg dir "$(printf 'd%.0s' {1..300})" '.undetected[].file |= "\($dir)/a.ts"' result.json >tmp.json
  mv tmp.json result.json
  TOOL_STATUS=4 render full typescript
  [ "${#output}" -lt 65536 ]
  [[ $output == *"more."* ]]
}

@test "the code fence is longer than any backtick run in the list" {
  with_undetected 1 'StringLiteral: ```'
  render full typescript
  [[ $output == *$'````text\n'* ]]
}

@test "the report links the run" {
  render full go
  [[ $output == *"https://example.com/run"* ]]
}

# ============================================================
# Pull request comment
# ============================================================

@test "a diff run of rust says that only the changed code was mutated" {
  render diff rust
  [[ $output == *"--in-diff"* ]]
}

@test "a diff run of python without a weekly result says that every mutant was tested" {
  BASELINE=missing render diff python
  [[ $output == *"No weekly result was found"* ]]
}

@test "a diff run of python whose weekly result was discarded says why every mutant was tested" {
  BASELINE=discarded render diff python
  [[ $output == *"changes files that the weekly state of mutmut cannot follow"*"mutmut tested every mutant"* ]]
  [[ $output == *"those whose status differs from the weekly run"* ]]
}

@test "a diff run of typescript whose weekly result was discarded says why every mutant was tested" {
  BASELINE=discarded render diff typescript
  [[ $output == *"changes files that the weekly state of StrykerJS cannot follow"*"StrykerJS tested every mutant"* ]]
}

@test "a diff run of typescript with a weekly result says that the result was reused" {
  BASELINE=found render diff typescript
  [[ $output == *"reused the weekly run"* ]]
}

@test "the undetected mutants outside the pull request are counted" {
  jq '.omitted = 7' result.json >tmp.json && mv tmp.json result.json
  BASELINE=found render diff python
  [[ $output == *"7 other undetected mutants"* ]]
}
