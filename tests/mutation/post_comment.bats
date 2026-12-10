#!/usr/bin/env bats
# Tests of scripts/mutation/post_comment.sh with a fake gh: the report of a pull request is one comment, updated in place.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/mutation"

setup() {
  load test-helper/fake_gh
  install_fake_gh
}

existing_comment() {
  jq -n --argjson id "$1" --arg login "$2" --arg body "$3" '[{id: $id, user: {login: $login}, body: $body}]' \
    >"$BATS_TEST_TMPDIR/listing"
}

post_comment() {
  GH_REPO=owner/repo PR_NUMBER=12 MARKER='<!-- marker -->' REPORT=$'<!-- marker -->\nreport' \
    run bash "$SCRIPTS_DIR/post_comment.sh"
}

@test "the first report of a pull request is a new comment" {
  post_comment
  [ "$status" -eq 0 ]
  [ "$(calls)" = "api --method POST repos/owner/repo/issues/12/comments -F body=@-" ]
  [ "$(cat "$BATS_TEST_TMPDIR/body")" = $'<!-- marker -->\nreport' ]
}

@test "a later report updates the comment of the marker" {
  existing_comment 99 'github-actions[bot]' $'<!-- marker -->\nold'
  post_comment
  [ "$(calls)" = "api --method PATCH repos/owner/repo/issues/comments/99 -F body=@-" ]
}

@test "a comment of the marker by someone else is not updated" {
  existing_comment 99 someone $'<!-- marker -->\nquoted'
  post_comment
  [[ $(calls) == *"--method POST"* ]]
}
