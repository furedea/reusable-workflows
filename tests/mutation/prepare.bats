#!/usr/bin/env bats
# Tests of scripts/mutation/prepare.sh: the validation of the language and the step outputs that locate the tool state.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

run_prepare() {
  : >"$BATS_TEST_TMPDIR/output"
  GITHUB_OUTPUT="$BATS_TEST_TMPDIR/output" LANGUAGE=$1 WORKING_DIRECTORY=$2 run bash "$SCRIPTS_DIR/prepare.sh"
}

output_value() {
  sed -n "s/^$1=//p" "$BATS_TEST_TMPDIR/output"
}

@test "the state of python is mutmut's mutants directory" {
  run_prepare python .
  [ "$status" -eq 0 ]
  [ "$(output_value state-path)" = "./mutants" ]
}

@test "the state of typescript is Stryker's incremental file" {
  run_prepare typescript packages/web
  [ "$status" -eq 0 ]
  [ "$(output_value state-path)" = "packages/web/reports/stryker-incremental.json" ]
}

@test "rust and go keep no state" {
  for language in rust go; do
    run_prepare "$language" .
    [ "$status" -eq 0 ] || return 1
    [ -z "$(output_value state-path)" ] || {
      echo "state-path is set for $language"
      return 1
    }
  done
}

@test "the cache key prefix names the language and depends on the working directory" {
  run_prepare python .
  local root_prefix
  root_prefix=$(output_value cache-key-prefix)
  run_prepare python sub
  local sub_prefix
  sub_prefix=$(output_value cache-key-prefix)

  [[ $root_prefix == mutation-python-*- ]]
  [ "$root_prefix" != "$sub_prefix" ]
}

@test "the cache key prefix is the same for the same working directory" {
  run_prepare typescript web
  local first
  first=$(output_value cache-key-prefix)
  run_prepare typescript web
  [ "$(output_value cache-key-prefix)" = "$first" ]
}

@test "an unknown language fails" {
  run_prepare java .
  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"java"* ]]
}
