#!/usr/bin/env bats
# Tests of scripts/mutation/post_issue.sh with a fake gh: the weekly report updates one Issue in place.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

setup() {
  load test-helper/fake_gh
  install_fake_gh
}

existing_issue() {
  jq -n --argjson number "$1" --arg state "$2" --arg body "$3" '[{number: $number, state: $state, body: $body}]' \
    >"$BATS_TEST_TMPDIR/listing"
}

post_issue() {
  GH_REPO=owner/repo MARKER='<!-- marker -->' TITLE='Surviving mutants: python' UNDETECTED=$1 \
    REPORT=$'<!-- marker -->\nreport' run bash "$SCRIPTS_DIR/post_issue.sh"
}

@test "survivors without an Issue create one with the title and the report" {
  post_issue 3
  [ "$status" -eq 0 ]
  [ "$(calls)" = "api --method POST repos/owner/repo/issues -f title=Surviving mutants: python -F body=@-" ]
  [ "$(cat "$BATS_TEST_TMPDIR/body")" = $'<!-- marker -->\nreport' ]
}

@test "survivors with an open Issue of the marker update its body" {
  existing_issue 7 open $'<!-- marker -->\nold'
  post_issue 3
  [ "$(calls)" = "api --method PATCH repos/owner/repo/issues/7 -f state=open -F body=@-" ]
}

@test "survivors with a closed Issue of the marker reopen it" {
  existing_issue 7 closed $'<!-- marker -->\nold'
  post_issue 3
  [ "$(calls)" = "api --method PATCH repos/owner/repo/issues/7 -f state=open -F body=@-" ]
}

@test "an Issue without the marker is left alone" {
  existing_issue 7 open 'another report'
  post_issue 3
  [ "$(calls)" = "api --method POST repos/owner/repo/issues -f title=Surviving mutants: python -F body=@-" ]
}

@test "the oldest Issue of the marker is the one updated" {
  jq -n '[{number: 9, state: "open", body: "<!-- marker -->"}, {number: 4, state: "open", body: "<!-- marker -->"}]' \
    >"$BATS_TEST_TMPDIR/listing"
  post_issue 3
  [[ $(calls) == *"issues/4 "* ]]
}

@test "a pull request with the marker is not taken for the Issue" {
  jq -n '[{number: 5, state: "open", body: "<!-- marker -->", pull_request: {}}]' >"$BATS_TEST_TMPDIR/listing"
  post_issue 3
  [[ $(calls) == *"--method POST"* ]]
}

@test "no survivors close the open Issue with the report" {
  existing_issue 7 open $'<!-- marker -->\nold'
  post_issue 0
  [ "$(calls)" = "api --method PATCH repos/owner/repo/issues/7 -f state=closed -f state_reason=completed -F body=@-" ]
}

@test "no survivors and no open Issue do nothing" {
  existing_issue 7 closed $'<!-- marker -->\nold'
  post_issue 0
  [ "$status" -eq 0 ]
  [ -z "$(calls)" ]
}
