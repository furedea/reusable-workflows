#!/usr/bin/env bats
# Tests of scripts/mutation/run_tool.sh with a fake command prefix that records the command line it would run and exits
# with FAKE_STATUS, so that the command of each language and mode is tested without the tools.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

setup() {
  readonly fake_bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$fake_bin" "$BATS_TEST_TMPDIR/out"
  cat >"$fake_bin/fake-env" <<'SH'
#!/usr/bin/env bash
echo "$*" >"$BATS_TEST_TMPDIR/command"
exit "${FAKE_STATUS:-0}"
SH
  chmod +x "$fake_bin/fake-env"
  cd "$BATS_TEST_TMPDIR" || return
}

run_tool() {
  PATH="$fake_bin:$PATH" LANGUAGE=$1 MODE=$2 COMMAND_PREFIX="fake-env --flag" OUTPUT_DIR="$BATS_TEST_TMPDIR/out" \
    BASE_REF=HEAD^1 run bash "$SCRIPTS_DIR/run_tool.sh"
}

recorded_command() {
  cat "$BATS_TEST_TMPDIR/command"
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

@test "python runs mutmut after the prefix in both modes" {
  for mode in full diff; do
    run_tool python "$mode"
    [ "$status" -eq 0 ] || return 1
    [ "$(recorded_command)" = "--flag mutmut run" ] || return 1
  done
}

@test "typescript runs Stryker in incremental mode with a fixed incremental file in both modes" {
  for mode in full diff; do
    run_tool typescript "$mode"
    [ "$status" -eq 0 ] || return 1
    [ "$(recorded_command)" = "--flag stryker run --incremental --incrementalFile reports/stryker-incremental.json" ] ||
      return 1
  done
}

@test "a full go run writes the gremlins report to the output directory" {
  run_tool go full
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag gremlins unleash --output $BATS_TEST_TMPDIR/out/gremlins.json" ]
}

@test "a diff go run passes the base ref to gremlins" {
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
