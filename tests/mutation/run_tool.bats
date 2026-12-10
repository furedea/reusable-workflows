#!/usr/bin/env bats
# Tests of scripts/mutation/run_tool.sh with a fake command prefix that records the command line it would run and exits
# with FAKE_STATUS, so that the command of each language and mode is tested without the tools.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

setup() {
  # Global on purpose: run_tool puts it first on PATH.
  readonly fake_bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$fake_bin" "$BATS_TEST_TMPDIR/out"
  cat >"$fake_bin/fake-env" <<'SH'
#!/usr/bin/env bash
echo "$*" >"$BATS_TEST_TMPDIR/command"
[[ -z ${FAKE_OUTPUT:-} ]] || echo "$FAKE_OUTPUT"
exit "${FAKE_STATUS:-0}"
SH
  chmod +x "$fake_bin/fake-env"
  cd "$BATS_TEST_TMPDIR" || return
}

run_tool() {
  PATH="$fake_bin:$PATH" LANGUAGE=$1 MODE=$2 COMMAND_PREFIX="fake-env --flag" OUTPUT_DIR="$BATS_TEST_TMPDIR/out" \
    BASE_REF=${BASE_REF:-HEAD^1} run bash "$SCRIPTS_DIR/run_tool.sh"
}

recorded_command() {
  cat "$BATS_TEST_TMPDIR/command"
}

# Commits a base, then a change that adds or modifies each given path.
commit_paths() {
  git init --quiet
  git config user.email test@example.com
  git config user.name test
  echo base >base.txt
  git add base.txt
  git commit --quiet -m base
  local _path
  for _path in "$@"; do
    mkdir -p "$(dirname "$_path")"
    echo changed >"$_path"
  done
  git add .
  git commit --quiet -m change
}

commit_change() {
  git init --quiet
  git config user.email test@example.com
  git config user.name test
  echo 'fn a() {}' >lib.rs
  git add lib.rs
  git commit --quiet -m base
  echo 'fn b() {}' >>lib.rs
  git commit --quiet -am change
}

# ============================================================
# Commands
# ============================================================

@test "a full python run runs mutmut on everything after the prefix" {
  run_tool python full
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag mutmut run" ]
}

@test "a diff python run tests only the mutants of the changed source files" {
  commit_paths src/sample/__init__.py src/sample/util.py lib.py tests/test_a.py tests/b_test.py conftest.py README.md
  run_tool python diff
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag mutmut run lib.x_* lib.xǁ* sample.x_* sample.xǁ* sample.util.x_* sample.util.xǁ*" ]
}

@test "a diff python run without changed source files runs nothing" {
  commit_paths tests/test_a.py README.md
  run_tool python diff
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/command" ]
}

@test "a diff python run whose changed files have no mutants is a completed run" {
  commit_paths src/constants.py
  FAKE_STATUS=1 FAKE_OUTPUT='AssertionError: Filtered for specific mutants, but nothing matches' run_tool python diff
  [ "$status" -eq 0 ]
}

@test "a full typescript run writes Stryker's result to a fixed incremental file" {
  run_tool typescript full
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag stryker run --incremental --incrementalFile reports/stryker-incremental.json" ]
}

@test "a diff typescript run mutates only the changed source files, with glob characters escaped" {
  commit_paths 'src/[id]/page.tsx' src/a.ts src/a.test.ts src/b.spec.tsx test/helpers.ts vitest.config.ts \
    src/types.d.ts README.md
  run_tool typescript diff
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag stryker run --incremental --incrementalFile reports/stryker-incremental.json --mutate src/\\[id\\]/page.tsx,src/a.ts" ]
}

@test "a diff typescript run without changed source files runs nothing" {
  commit_paths src/a.test.ts README.md
  run_tool typescript diff
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/command" ]
}

@test "a diff run lists the changed files that remain, unquoted, in the output directory" {
  commit_paths src/a.py
  git rm --quiet src/a.py
  mkdir -p src
  echo changed >src/b.py
  echo changed >src/テスト.py
  git add src
  git commit --quiet -m more
  run_tool go diff
  [ "$(cat "$BATS_TEST_TMPDIR/out/changed.txt")" = $'src/b.py\nsrc/テスト.py' ]
}

@test "a full go run writes the gremlins report to the output directory" {
  run_tool go full
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag gremlins unleash --output $BATS_TEST_TMPDIR/out/gremlins.json" ]
}

@test "a diff go run passes the base ref to gremlins" {
  commit_paths main.go
  run_tool go diff
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag gremlins unleash --output $BATS_TEST_TMPDIR/out/gremlins.json --diff HEAD^1" ]
}

@test "a full rust run runs cargo mutants on everything and writes mutants.out to the output directory" {
  run_tool rust full
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag cargo mutants --output $BATS_TEST_TMPDIR/out" ]
}

@test "a diff rust run passes the diff against the base ref to cargo mutants" {
  commit_change
  run_tool rust diff
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag cargo mutants --output $BATS_TEST_TMPDIR/out --in-diff $BATS_TEST_TMPDIR/out/pr.diff" ]
  grep -qx '+fn b() {}' "$BATS_TEST_TMPDIR/out/pr.diff"
}

@test "a diff rust run of a workspace member names the files relative to the workspace root" {
  git init --quiet
  git config user.email test@example.com
  git config user.name test
  printf '[workspace]\nmembers = ["crates/foo"]\n' >Cargo.toml
  mkdir -p crates/foo/src
  echo '[package]' >crates/foo/Cargo.toml
  echo 'fn a() {}' >crates/foo/src/lib.rs
  git add .
  git commit --quiet -m base
  echo 'fn b() {}' >>crates/foo/src/lib.rs
  git commit --quiet -am change
  cd crates/foo || return
  run_tool rust diff
  [ "$status" -eq 0 ]
  grep -q '^+++ b/crates/foo/src/lib.rs$' "$BATS_TEST_TMPDIR/out/pr.diff"
}

@test "a diff rust run names a non-ASCII file without quoting it" {
  commit_paths src/テスト.rs
  run_tool rust diff
  grep -q '^+++ b/src/テスト.rs$' "$BATS_TEST_TMPDIR/out/pr.diff"
}

# ============================================================
# Exit status
# ============================================================

@test "cargo mutants' statuses for missed mutants and timeouts count as a completed run" {
  for code in 2 3; do
    FAKE_STATUS=$code run_tool rust full
    [ "$status" -eq 0 ] || {
      echo "status $code was not completed"
      return 1
    }
  done
}

@test "a failing baseline of cargo mutants fails" {
  FAKE_STATUS=4 run_tool rust full
  [ "$status" -eq 4 ]
}

@test "any nonzero status of the other tools fails with that status" {
  for language in python go typescript; do
    FAKE_STATUS=2 run_tool "$language" full
    [ "$status" -eq 2 ] || {
      echo "$language did not fail"
      return 1
    }
  done
}

@test "an unknown mode fails" {
  run_tool python partial
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"partial"* ]]
}
