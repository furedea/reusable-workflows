#!/usr/bin/env bats
# Tests of scripts/mutation/state_is_stale.sh, which decides from a pull request's `git diff --name-status` whether the
# restored state of mutmut or Stryker can still be reused.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

decide() {
  LANGUAGE=${LANGUAGE:-python} run bash "$SCRIPTS_DIR/state_is_stale.sh" <<<"$1"
}

# ============================================================
# python (mutmut)
# ============================================================

@test "changed source and test files keep the state" {
  decide $'M\tsrc/sample/__init__.py\nA\ttests/test_new.py'
  [ "$status" -eq 1 ]
}

@test "a deleted file makes the state stale" {
  decide $'D\ttests/test_old.py'
  [ "$status" -eq 0 ]
}

@test "a renamed file makes the state stale" {
  decide $'R100\ttests/test_old.py\ttests/test_new.py'
  [ "$status" -eq 0 ]
}

@test "a changed conftest.py makes the state stale" {
  for conftest in conftest.py tests/unit/conftest.py; do
    decide $'M\t'"$conftest"
    [ "$status" -eq 0 ] || {
      echo "$conftest kept the state"
      return 1
    }
  done
}

@test "a changed non-Python file such as the lock file makes the state stale" {
  decide $'M\tuv.lock'
  [ "$status" -eq 0 ]
}

@test "a changed helper module in a test directory makes the state stale" {
  for helper in tests/helpers.py tests/unit/fixtures/data.py test/support.py; do
    decide $'M\t'"$helper"
    [ "$status" -eq 0 ] || {
      echo "$helper kept the state"
      return 1
    }
  done
}

@test "changed test files in a test directory keep the state" {
  decide $'M\ttests/unit/test_a.py\nM\ttests/b_test.py'
  [ "$status" -eq 1 ]
}

@test "changed documentation keeps the state" {
  decide $'M\tREADME.md\nM\tdocs/guide.txt\nM\tCHANGELOG.rst'
  [ "$status" -eq 1 ]
}

@test "an empty diff keeps the state" {
  decide ''
  [ "$status" -eq 1 ]
}

# ============================================================
# typescript (Stryker)
# ============================================================

@test "typescript: changed source and test files keep the state" {
  LANGUAGE=typescript decide $'M\tsrc/age.ts\nM\tsrc/age.test.ts\nA\ttest/b.spec.tsx'
  [ "$status" -eq 1 ]
}

@test "typescript: a deleted test file keeps the state, since Stryker re-tests what it killed" {
  LANGUAGE=typescript decide $'D\tsrc/age.test.ts'
  [ "$status" -eq 1 ]
}

@test "typescript: a changed snapshot makes the state stale" {
  LANGUAGE=typescript decide $'M\tsrc/__snapshots__/age.test.ts.snap'
  [ "$status" -eq 0 ]
}

@test "typescript: a changed non-source file such as the lock file makes the state stale" {
  LANGUAGE=typescript decide $'M\tpnpm-lock.yaml'
  [ "$status" -eq 0 ]
}

@test "typescript: a changed helper module in a test directory makes the state stale" {
  LANGUAGE=typescript decide $'M\ttest/helpers.ts'
  [ "$status" -eq 0 ]
}

@test "typescript: changed documentation keeps the state" {
  LANGUAGE=typescript decide $'M\tREADME.md'
  [ "$status" -eq 1 ]
}
