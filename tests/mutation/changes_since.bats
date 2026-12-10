#!/usr/bin/env bats
# Tests of scripts/mutation/changes_since.sh with a fake gh: the files changed between the commit of the cached state and
# the pull request, in the format of `git diff --name-status` relative to the working directory.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

setup() {
  load test-helper/fake_gh
  install_fake_gh
}

# The files of the comparison, as a jq expression.
compared_files() {
  jq -n "{files: $1}" >"$BATS_TEST_TMPDIR/listing"
}

changes_since() {
  GH_REPO=owner/repo HEAD_SHA=head WORKING_DIRECTORY=${WORKING_DIRECTORY:-.} \
    run bash "$SCRIPTS_DIR/changes_since.sh" "$1"
}

@test "the files are compared from the cached commit to the pull request's merge commit" {
  compared_files '[]'
  changes_since cached
  [ "$status" -eq 0 ]
  [[ $(cat "$BATS_TEST_TMPDIR/paginated") == *"repos/owner/repo/compare/cached...head"* ]]
}

@test "each changed file is listed with its kind of change" {
  compared_files '[{filename: "src/a.py", status: "modified"}, {filename: "tests/b.py", status: "removed"},
    {filename: "c.snap", status: "added"}, {filename: "new.py", previous_filename: "old.py", status: "renamed"}]'
  changes_since cached
  [ "$output" = $'M\tsrc/a.py\nD\ttests/b.py\nA\tc.snap\nR\told.py\tnew.py' ]
}

@test "only the files in the working directory are listed, relative to it" {
  compared_files '[{filename: "web/src/a.ts", status: "modified"}, {filename: "api/main.go", status: "modified"},
    {filename: "web-old/x.ts", status: "modified"}]'
  WORKING_DIRECTORY=web changes_since cached
  [ "$output" = $'M\tsrc/a.ts' ]
}

@test "a comparison of 300 files, where the API stops listing them, fails" {
  compared_files '[range(300) | {filename: "src/f\(.).py", status: "modified"}]'
  changes_since cached
  [ "$status" -ne 0 ]
}

@test "a failed comparison fails" {
  touch "$BATS_TEST_TMPDIR/gh_fails"
  changes_since cached
  [ "$status" -ne 0 ]
}
