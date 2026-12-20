#!/usr/bin/env bats
# Exercise both pre-checkout guards with the same inputs that the runner supplies.
# bats file_tags=stateful

setup() {
  export SOURCE_REPO=owner/workflows SOURCE_SHA=0123456789abcdef0123456789abcdef01234567
  export CONFIG_PATH=config/auto_merge.json GITHUB_OUTPUT="$BATS_TEST_TMPDIR/output"
  cd "$BATS_TEST_TMPDIR"
  local _job
  for _job in review-gate auto-merge; do
    ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).fetch("jobs").fetch(ARGV[1]).fetch("steps")
      .find { |step| step["id"] == "source" }.fetch("run")' \
      "$BATS_TEST_DIRNAME/../../.github/workflows/$_job.yml" "$_job" >"$_job.sh"
  done
}

@test "checkout uses a clean destination and the reusable job's repository and SHA" {
  mkdir original
  for job in review-gate auto-merge; do
    ln -s original .auto-merge
    >"$GITHUB_OUTPUT"
    CONFIG_PATH=config/alternate.json bash -eo pipefail "$job.sh"
    [ ! -L .auto-merge ]
    [ -d original ]
    [ "$(cat "$GITHUB_OUTPUT")" = "repository=$SOURCE_REPO"$'\n'"sha=$SOURCE_SHA" ]
  done
}

@test "a missing repository or invalid pin cannot fall back to the caller" {
  for job in review-gate auto-merge; do
    SOURCE_REPO='' run bash -eo pipefail "$job.sh"
    [ "$status" -ne 0 ]
    SOURCE_SHA=main run bash -eo pipefail "$job.sh"
    [ "$status" -ne 0 ]
  done
}

@test "policy paths cannot escape the checkout or inject sparse patterns" {
  for job in review-gate auto-merge; do
    for path in /file.json ../file.json config/../../file.json '*.json' $'file.json\nother.json'; do
      CONFIG_PATH="$path" run bash -eo pipefail "$job.sh"
      [ "$status" -ne 0 ] || { echo "$job accepted $path"; return 1; }
    done
  done
}
