#!/usr/bin/env bats
# Tests of scripts/base-tests/restore_base_tests.sh: the tests that come back from the base commit, the pull request's
# test files that go away, and the paths that the script rejects.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/base-tests"

setup() {
  cd "$BATS_TEST_TMPDIR" || return
  git init --quiet
  git config user.email test@example.com
  git config user.name test

  mkdir -p tests/unit
  printf 'base\n' >tests/test_base.py
  printf 'deleted\n' >tests/test_deleted.py
  printf 'unit\n' >tests/unit/test_unit.py
  printf 'impl\n' >impl.py
  git add --all
  git commit --quiet -m base
  BASE_COMMIT=$(git rev-parse HEAD)

  # The pull request: it changes and deletes a base test, adds a test, and changes the implementation.
  printf 'changed\n' >tests/test_base.py
  rm tests/test_deleted.py
  printf 'added\n' >tests/test_added.py
  printf 'changed impl\n' >impl.py
  git add --all
  git commit --quiet -m pull-request
}

restore() {
  BASE_SHA=${BASE_SHA:-$BASE_COMMIT} TEST_PATHS=${TEST_PATHS-tests} run bash "$SCRIPTS_DIR/restore_base_tests.sh"
}

# ============================================================
# The tests that the pull request changes
# ============================================================

@test "a changed test comes back from the base commit" {
  restore
  [ "$status" -eq 0 ]
  [ "$(cat tests/test_base.py)" = base ]
}

@test "a deleted test comes back from the base commit" {
  restore
  [ "$status" -eq 0 ]
  [ "$(cat tests/test_deleted.py)" = deleted ]
}

@test "a test that only the pull request adds is removed" {
  restore
  [ "$status" -eq 0 ]
  [ ! -e tests/test_added.py ]
}

@test "the implementation stays the pull request's" {
  restore
  [ "$status" -eq 0 ]
  [ "$(cat impl.py)" = 'changed impl' ]
}

@test "a test directory that the pull request renames comes back at its base path" {
  git mv tests/unit tests/renamed
  TEST_PATHS=tests restore
  [ "$status" -eq 0 ]
  [ -d tests/unit ]
  [ ! -e tests/renamed ]
}

@test "a trailing / names the same directory" {
  TEST_PATHS='tests/' restore
  [ "$status" -eq 0 ]
  [ "$(cat tests/test_base.py)" = base ]
}

@test "a test path with glob characters is restored literally" {
  mkdir -p 'tests/[id]'
  printf 'page\n' >'tests/[id]/test_page.py'
  git add --all
  git commit --quiet -m page
  BASE_COMMIT=$(git rev-parse HEAD)
  git rm --quiet -r 'tests/[id]'
  git commit --quiet -m delete
  TEST_PATHS='tests/[id]' restore
  [ "$status" -eq 0 ]
  [ "$(cat 'tests/[id]/test_page.py')" = page ]
}

# ============================================================
# Paths that the base commit does not have
# ============================================================

@test "a path that only the pull request adds is removed with a warning" {
  mkdir -p new-tests
  printf 'new\n' >new-tests/test_new.py
  TEST_PATHS=$'tests\nnew-tests' restore
  [ "$status" -eq 0 ]
  [ ! -e new-tests ]
  [[ $output == *"::warning::"*new-tests* ]]
}

@test "a run that restores nothing fails" {
  mkdir -p new-tests
  TEST_PATHS=new-tests restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"* ]]
}

@test "an empty test-paths fails" {
  TEST_PATHS= restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"* ]]
}

# ============================================================
# Rejected paths
# ============================================================

@test "an absolute path fails" {
  TEST_PATHS=/tests restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"absolute"* ]]
}

@test "a .. component fails" {
  TEST_PATHS=../tests restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*".."* ]]
}

@test "a . component fails" {
  TEST_PATHS=./tests restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"* ]]
}

@test "the repository root fails" {
  TEST_PATHS=. restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"* ]]
}

@test "// fails" {
  TEST_PATHS=tests//unit restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"* ]]
}

@test ".git fails" {
  TEST_PATHS=.git/config restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*".git"* ]]
}

@test "a symlink above the path fails and leaves its target alone" {
  mkdir -p "$BATS_TEST_TMPDIR/outside/unit"
  printf 'outside\n' >"$BATS_TEST_TMPDIR/outside/unit/test_outside.py"
  rm -r tests
  ln -s "$BATS_TEST_TMPDIR/outside" tests
  TEST_PATHS=tests/unit restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"symlink"* ]]
  [ "$(cat "$BATS_TEST_TMPDIR/outside/unit/test_outside.py")" = outside ]
}

@test "a path that the pull request turned into a symlink is replaced by the base version" {
  mkdir -p "$BATS_TEST_TMPDIR/outside"
  printf 'outside\n' >"$BATS_TEST_TMPDIR/outside/test_outside.py"
  rm -r tests
  ln -s "$BATS_TEST_TMPDIR/outside" tests
  TEST_PATHS=tests restore
  [ "$status" -eq 0 ]
  [ -d tests ]
  [ "$(cat "$BATS_TEST_TMPDIR/outside/test_outside.py")" = outside ]
  [ "$(cat tests/test_base.py)" = base ]
}

# ============================================================
# BASE_SHA
# ============================================================

@test "a base commit that is not in the checkout fails" {
  BASE_SHA=0000000000000000000000000000000000000000 restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"not in the checkout"* ]]
}

@test "a revision that is not a full SHA fails" {
  BASE_SHA=HEAD restore
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"full commit SHA"* ]]
}

@test "an empty BASE_SHA fails" {
  BASE_SHA= run bash "$SCRIPTS_DIR/restore_base_tests.sh"
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"* ]]
}
