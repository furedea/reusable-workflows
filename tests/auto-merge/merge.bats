#!/usr/bin/env bats
# Resolve workflow_run candidates without trusting PR content or losing API errors.

readonly SCRIPT="$BATS_TEST_DIRNAME/../../scripts/auto-merge/merge.sh"

setup() {
  export GITHUB_EVENT_PATH="$BATS_TEST_TMPDIR/event.json"
  export GITHUB_REPOSITORY=owner/repo POLICY="policy file.json"
  export HEAD_SHA=0123456789abcdef0123456789abcdef01234567 PR_NUMBER=''
  export PATH="$BATS_TEST_TMPDIR:$PATH"
  echo '{"workflow_run":{"pull_requests":[]}}' >"$GITHUB_EVENT_PATH"
  echo '[]' >"$BATS_TEST_TMPDIR/pages"
  cat >"$BATS_TEST_TMPDIR/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >"$BATS_TEST_TMPDIR/query"
cat "$BATS_TEST_TMPDIR/pages"
exit "${API_STATUS:-0}"
GH
  cat >"$BATS_TEST_TMPDIR/gh-auto-merge" <<'CLI'
#!/usr/bin/env bash
set -euo pipefail
[[ $# == 9 && $1 == merge && $2 == --repo && $3 == owner/repo &&
   $4 == --number && $6 == --config && $7 == 'policy file.json' &&
   $8 == --update-next-behind && $9 == --json ]]
echo "$5" >>"$BATS_TEST_TMPDIR/merged"
if [[ -n "${RAW_OUTPUT:-}" ]]; then
  printf '%s\n' "$RAW_OUTPUT"
elif [[ "${MERGE_PR:-}" == "$5" ]]; then
  printf '{"outcome":"merged","number":%s}\n' "$5"
else
  printf '{"outcome":"%s","number":%s}\n' "${DEFAULT_OUTCOME:-blocked}" "$5"
fi
exit "${MERGE_STATUS:-0}"
CLI
  chmod +x "$BATS_TEST_TMPDIR/gh" "$BATS_TEST_TMPDIR/gh-auto-merge"
}

# bats file_tags=stateful
@test "an explicit number takes precedence over associated pull requests without a lookup" {
  echo '{"workflow_run":{"pull_requests":[{"number":2}]}}' >"$GITHUB_EVENT_PATH"
  PR_NUMBER=42 run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/merged")" = 42 ]
  [ ! -e "$BATS_TEST_TMPDIR/query" ]
}

@test "associated numbers run first, then remaining open non-draft pull requests in ascending order" {
  echo '{"workflow_run":{"pull_requests":[{"number":34},{"number":12}]}}' >"$GITHUB_EVENT_PATH"
  cat >"$BATS_TEST_TMPDIR/pages" <<'JSON'
[{"number":50,"draft":false},{"number":12,"draft":false},{"number":9,"draft":true}]
[{"number":7,"draft":false},{"number":34,"draft":false}]
JSON
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/query")" = 'api --paginate repos/owner/repo/pulls?state=open&per_page=100' ]
  [ "$(cat "$BATS_TEST_TMPDIR/merged")" = $'34\n12\n7\n50' ]
}

@test "an empty association prioritizes exact head matches then sweeps remaining open non-draft pull requests" {
  jq -n --arg sha "$HEAD_SHA" '[
      {number:10,draft:false,head:{sha:($sha+"0")}},
      {number:5,draft:true,head:{sha:"other"}},
      {number:3,draft:false,head:{sha:$sha}}
    ],
    [
      {number:2,draft:false,head:{sha:$sha}},
      {number:1,draft:false,head:{sha:"different"}}
    ]' >"$BATS_TEST_TMPDIR/pages"
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/query")" = 'api --paginate repos/owner/repo/pulls?state=open&per_page=100' ]
  [ "$(cat "$BATS_TEST_TMPDIR/merged")" = $'2\n3\n1\n10' ]
}

@test "stops sweeping immediately after a pull request merges" {
  echo '{"workflow_run":{"pull_requests":[{"number":10}]}}' >"$GITHUB_EVENT_PATH"
  cat >"$BATS_TEST_TMPDIR/pages" <<'JSON'
[{"number":10,"draft":false},{"number":4,"draft":false},{"number":8,"draft":false}]
JSON
  MERGE_PR=4 DEFAULT_OUTCOME=pending run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/merged")" = $'10\n4' ]
}

@test "no open or associated pull requests is a successful no-op" {
  echo '[{"number":1,"draft":true,"head":{"sha":"different"}}]' >"$BATS_TEST_TMPDIR/pages"
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/merged" ]
}

@test "an incomplete API response never merges a partial list" {
  echo '{"workflow_run":{"pull_requests":[{"number":7}]}}' >"$GITHUB_EVENT_PATH"
  jq -n --arg sha "$HEAD_SHA" '[{number:7,head:{sha:$sha}}]' >"$BATS_TEST_TMPDIR/pages"
  API_STATUS=1 run bash "$SCRIPT"
  [ "$status" -ne 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/merged" ]
}

@test "invalid candidate data fails before any merge" {
  echo '{"workflow_run":{"pull_requests":[{"number":1},{"number":"2\n3"}]}}' >"$GITHUB_EVENT_PATH"
  run bash "$SCRIPT"
  [ "$status" -ne 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/query" ]
  [ ! -e "$BATS_TEST_TMPDIR/merged" ]
}

@test "invalid explicit numbers cannot trigger a lookup or a merge" {
  for value in -1 1.5 '1,2'; do
    PR_NUMBER="$value" run bash "$SCRIPT"
    [ "$status" -ne 0 ]
    [ ! -e "$BATS_TEST_TMPDIR/query" ]
    [ ! -e "$BATS_TEST_TMPDIR/merged" ]
  done
}

@test "a missing or abbreviated head cannot select unrelated pull requests" {
  for value in '' abc1234; do
    HEAD_SHA="$value" run bash "$SCRIPT"
    [ "$status" -ne 0 ]
    [ ! -e "$BATS_TEST_TMPDIR/query" ]
    [ ! -e "$BATS_TEST_TMPDIR/merged" ]
  done
}

@test "a CLI error fails the job" {
  PR_NUMBER=12 MERGE_STATUS=2 run bash "$SCRIPT"
  [ "$status" -eq 2 ]
}

@test "malformed CLI output without an outcome fails the job" {
  PR_NUMBER=12 RAW_OUTPUT='{}' run bash "$SCRIPT"
  [ "$status" -ne 0 ]
}
