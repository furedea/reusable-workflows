#!/usr/bin/env bats
# Tests of scripts/mutation/collect_undetected.sh on the result files of real runs of each tool (gremlins' file is written
# after its JSON format), copied where the tools write them: the working directory, or the output directory.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"
readonly FIXTURES="$BATS_TEST_DIRNAME/fixtures"

setup() {
  mkdir -p "$BATS_TEST_TMPDIR/work" "$BATS_TEST_TMPDIR/out"
  cd "$BATS_TEST_TMPDIR/work" || return
}

collect() {
  LANGUAGE=$1 MODE=${MODE:-diff} OUTPUT_DIR="$BATS_TEST_TMPDIR/out" run bash "$SCRIPTS_DIR/collect_undetected.sh" \
    "${@:2}"
}

result() {
  jq -c "$1" <<<"$output"
}

# ============================================================
# Each tool
# ============================================================

@test "rust lists cargo mutants' missed mutants with their positions" {
  cp -R "$FIXTURES/rust/mutants.out" "$BATS_TEST_TMPDIR/out"
  collect rust
  [ "$status" -eq 0 ]
  [ "$(result '.undetected | length')" -eq 6 ]
  [ "$(result '.undetected[0]')" = '{"file":"src/lib.rs","line":2,"column":5,"mutant":"replace is_adult -> bool with true","status":"missed"}' ]
}

@test "rust counts the outcomes that cargo mutants reports" {
  cp -R "$FIXTURES/rust/mutants.out" "$BATS_TEST_TMPDIR/out"
  collect rust
  [ "$(result .counts)" = '[{"status":"caught","count":2},{"status":"missed","count":6},{"status":"timeout","count":0},{"status":"unviable","count":0}]' ]
}

@test "python lists mutmut's survived and untested mutants with their source positions" {
  cp -R "$FIXTURES/python/baseline/mutants" .
  collect python
  [ "$status" -eq 0 ]
  [ "$(result '[.undetected[].status]')" = '["survived","survived","no tests","no tests"]' ]
  [ "$(result '.undetected[0]')" = '{"file":"src/sample/__init__.py","line":2,"column":15,"mutant":"sample.x_is_adult__mutmut_1","status":"survived"}' ]
}

@test "python counts mutmut's statuses" {
  cp -R "$FIXTURES/python/after/mutants" .
  collect python
  [ "$(result .counts)" = '[{"status":"killed","count":2},{"status":"no tests","count":1}]' ]
  [ "$(result '[.undetected[].mutant]')" = '["sample.x_double__mutmut_1"]' ]
}

@test "go lists gremlins' lived and not covered mutants" {
  cp "$FIXTURES/go/gremlins.json" "$BATS_TEST_TMPDIR/out/"
  collect go
  [ "$status" -eq 0 ]
  [ "$(result .undetected)" = '[{"file":"main.go","line":21,"column":7,"mutant":"CONDITIONALS_BOUNDARY","status":"LIVED"},{"file":"main.go","line":25,"column":11,"mutant":"ARITHMETIC_BASE","status":"NOT COVERED"}]' ]
  [ "$(result .counts)" = '[{"status":"KILLED","count":1},{"status":"LIVED","count":1},{"status":"NOT COVERED","count":1},{"status":"NOT VIABLE","count":1}]' ]
}

@test "typescript lists Stryker's survived and uncovered mutants from the incremental file" {
  mkdir reports && cp "$FIXTURES/typescript/after/reports/stryker-incremental.json" reports/
  collect typescript
  [ "$status" -eq 0 ]
  [ "$(result '[.undetected[] | "\(.file):\(.line):\(.column) \(.mutant) \(.status)"]')" = '["src/age.ts:2:10 ConditionalExpression: true Survived","src/age.ts:2:10 EqualityOperator: age > 18 Survived"]' ]
  [ "$(result .counts)" = '[{"status":"Killed","count":7},{"status":"Survived","count":2}]' ]
}

@test "a multi-line replacement is listed on one line" {
  mkdir reports
  jq -n '{files: {"src/a.ts": {mutants: [{mutatorName: "BlockStatement", replacement: "{\n}", status: "Survived",
    location: {start: {line: 1, column: 1}, end: {line: 2, column: 1}}}]}}}' >reports/stryker-incremental.json
  collect typescript
  [ "$(result '.undetected[0].mutant')" = '"BlockStatement: { }"' ]
}

# ============================================================
# Changed files
# ============================================================

@test "given the changed files, python counts and lists only their mutants" {
  cp -R "$FIXTURES/python/after/mutants" .
  cp "$FIXTURES/python/baseline/mutants/src/sample/__init__.py.meta" mutants/src/other.py.meta
  printf 'src/sample/__init__.py\nREADME.md\n' >changed.txt
  collect python changed.txt
  [ "$(result .counts)" = '[{"status":"killed","count":2},{"status":"no tests","count":1}]' ]
  [ "$(result '[.undetected[].file] | unique')" = '["src/sample/__init__.py"]' ]
}

@test "given the changed files, typescript counts and lists only their mutants" {
  mkdir reports && cp "$FIXTURES/typescript/after/reports/stryker-incremental.json" reports/
  echo src/age.ts >changed.txt
  collect typescript changed.txt
  [ "$(result .counts)" = '[{"status":"Killed","count":3},{"status":"Survived","count":2}]' ]
}

# ============================================================
# No result
# ============================================================

@test "in a diff run no result file gives an empty result" {
  for language in python rust go typescript; do
    collect "$language"
    [ "$status" -eq 0 ] || return 1
    [ "$(result .)" = '{"counts":[],"undetected":[]}' ] || {
      echo "$language: $output"
      return 1
    }
  done
}

@test "in a full run no result file fails, so that the weekly Issue is not closed" {
  for language in python rust go typescript; do
    MODE=full collect "$language"
    [ "$status" -eq 1 ] || {
      echo "$language: status $status"
      return 1
    }
    [[ $output == *"::error::"*"no result"* ]] || {
      echo "$language: $output"
      return 1
    }
  done
}
