#!/usr/bin/env bats
# Tests of scripts/mutation/prepare.sh: the validation of the language.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

run_prepare() {
  LANGUAGE=$1 run bash "$SCRIPTS_DIR/prepare.sh"
}

@test "the four languages are accepted" {
  for language in python rust go typescript; do
    run_prepare "$language"
    [ "$status" -eq 0 ] || {
      echo "$language was rejected"
      return 1
    }
  done
}

@test "an unknown language fails" {
  run_prepare java
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"java"* ]]
}
