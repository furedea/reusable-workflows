#!/usr/bin/env bats
# Tests of scripts/mutation/select_relevant.sh, which keeps the undetected mutants that a pull request is responsible for
# after an incremental run of mutmut or Stryker.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"
readonly FIXTURES="$BATS_TEST_DIRNAME/fixtures"

setup() {
  cd "$BATS_TEST_TMPDIR" || return
}

undetected() {
  jq -n --arg file "$1" --arg status "$2" \
    '{counts: [], undetected: [{file: $file, line: 1, column: 1, mutant: "m", status: $status}]}'
}

select_relevant() {
  run bash "$SCRIPTS_DIR/select_relevant.sh" "$@"
}

listed_files() {
  jq -c '[.undetected[].file]' <<<"$output"
}

@test "an undetected mutant in a changed file is listed" {
  undetected src/a.py survived >after.json
  echo src/a.py >changed.txt
  select_relevant after.json changed.txt
  [ "$status" -eq 0 ]
  [ "$(listed_files)" = '["src/a.py"]' ]
}

@test "an undetected mutant whose status is not in the baseline is listed even in an unchanged file" {
  undetected src/a.py survived >after.json
  undetected src/a.py "no tests" >baseline.json
  : >changed.txt
  select_relevant after.json changed.txt baseline.json
  [ "$(listed_files)" = '["src/a.py"]' ]
}

@test "an undetected mutant of the baseline in an unchanged file is omitted and counted" {
  undetected src/a.py survived >after.json
  cp after.json baseline.json
  echo src/b.py >changed.txt
  select_relevant after.json changed.txt baseline.json
  [ "$(listed_files)" = '[]' ]
  [ "$(jq .omitted <<<"$output")" -eq 1 ]
}

@test "without a baseline only the changed files are listed" {
  undetected src/a.py survived >after.json
  : >changed.txt
  select_relevant after.json changed.txt
  [ "$(listed_files)" = '[]' ]
  [ "$(jq .omitted <<<"$output")" -eq 1 ]
}

@test "a pull request that adds only a test lists the survivors that its test turned from uncovered" {
  mkdir -p before/reports after/reports
  cp "$FIXTURES/typescript/baseline/reports/stryker-incremental.json" before/reports/
  cp "$FIXTURES/typescript/after/reports/stryker-incremental.json" after/reports/
  (cd before && LANGUAGE=typescript OUTPUT_DIR=. bash "$SCRIPTS_DIR/collect_undetected.sh") >baseline.json
  (cd after && LANGUAGE=typescript OUTPUT_DIR=. bash "$SCRIPTS_DIR/collect_undetected.sh") >after.json
  echo src/age.test.ts >changed.txt
  select_relevant after.json changed.txt baseline.json
  [ "$(jq -c '[.undetected[] | .status]' <<<"$output")" = '["Survived","Survived"]' ]
  [ "$(jq .omitted <<<"$output")" -eq 0 ]
}
