#!/usr/bin/env bats
# Tests of scripts/base-tests/run_base_tests.sh with a fake command prefix that records the command line it would run,
# so that the words of the caller are tested without running a test suite.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/base-tests"

setup() {
  # Global on purpose: run_base_tests puts it first on PATH.
  readonly fake_bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$fake_bin"
  cat >"$fake_bin/fake-env" <<'SH'
#!/usr/bin/env bash
echo "$*" >"$BATS_TEST_TMPDIR/command"
exit "${FAKE_STATUS:-0}"
SH
  chmod +x "$fake_bin/fake-env"
  cd "$BATS_TEST_TMPDIR" || return
}

recorded_command() {
  cat "$BATS_TEST_TMPDIR/command"
}

@test "the prefix runs before the test command" {
  PATH="$fake_bin:$PATH" COMMAND_PREFIX="fake-env --flag" TEST_COMMAND="pytest -q" \
    run bash "$SCRIPTS_DIR/run_base_tests.sh"
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "--flag pytest -q" ]
}

@test "an empty prefix runs the test command alone" {
  PATH="$fake_bin:$PATH" COMMAND_PREFIX="" TEST_COMMAND="fake-env -q" run bash "$SCRIPTS_DIR/run_base_tests.sh"
  [ "$status" -eq 0 ]
  [ "$(recorded_command)" = "-q" ]
}

@test "a failing test command fails with its status and names the base tests" {
  PATH="$fake_bin:$PATH" FAKE_STATUS=3 COMMAND_PREFIX="fake-env" TEST_COMMAND="pytest" \
    run bash "$SCRIPTS_DIR/run_base_tests.sh"
  [ "$status" -eq 3 ]
  [[ $output == *"::error::"*"status 3"* ]]
}

@test "an empty test command fails" {
  TEST_COMMAND="" run bash "$SCRIPTS_DIR/run_base_tests.sh"
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"test-command"* ]]
}

@test "a test command that spans lines fails instead of running its first line" {
  TEST_COMMAND=$'pytest\npytest -m slow' run bash "$SCRIPTS_DIR/run_base_tests.sh"
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"one line"* ]]
}
