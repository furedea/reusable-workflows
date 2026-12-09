#!/usr/bin/env bats
# Tests of scripts/mutation/python_state_is_stale.sh, which decides from a pull request's `git diff --name-status`
# whether mutmut's restored state can still be reused.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

decide() {
  run bash "$SCRIPTS_DIR/python_state_is_stale.sh" <<<"$1"
}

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
