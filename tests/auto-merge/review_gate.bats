#!/usr/bin/env bats
# Verify review-gate reporting and pull_request_review rerun synchronization.
# bats file_tags=stateful

readonly SCRIPT="$BATS_TEST_DIRNAME/../../scripts/auto-merge/review_gate.sh"
readonly SHA="0123456789abcdef0123456789abcdef01234567"

setup() {
  export GITHUB_REPOSITORY=owner/repo
  export GITHUB_EVENT_NAME=pull_request_review
  export GITHUB_RUN_ID=9001
  export GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary.md"
  STATUS_FILE="$BATS_TEST_TMPDIR/status.json"
  export GATE_OUTPUT
  export PR_NUMBER=42
  export POLICY="config/auto_merge.json"
  export APPROVER=furedea
  export RERUN_POLL_ATTEMPTS=3
  export RERUN_POLL_SLEEP_SECONDS=0
  export GH_AUTO_MERGE_BIN="$BATS_TEST_TMPDIR/gh-auto-merge"
  export PATH="$BATS_TEST_TMPDIR:$PATH"

  cat >"$GH_AUTO_MERGE_BIN" <<'CLI'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "${GATE_OUTPUT:?}"
exit "${GATE_STATUS:-0}"
CLI

  cat >"$BATS_TEST_TMPDIR/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"$BATS_TEST_TMPDIR/gh.log"
if [[ "$1" == api && "$2" == -X && "$3" == POST && "$4" == repos/owner/repo/statuses/* && "$5" == --input && "$6" == - ]]; then
  cat >"$BATS_TEST_TMPDIR/status.json"
  exit "${STATUS_API_STATUS:-0}"
fi
if [[ "$1" == api && "$2" == "repos/owner/repo/actions/runs/9001" ]]; then
  if [[ "${RUN_LOOKUP_STATUS:-0}" -ne 0 ]]; then
    exit "$RUN_LOOKUP_STATUS"
  fi
  printf '%s\n' "${WORKFLOW_ID:-777}"
  exit 0
fi
if [[ "$1" == api && "$2" == repos/owner/repo/actions/workflows/777/runs* ]]; then
  count_file="$BATS_TEST_TMPDIR/poll_count"
  count=0
  [[ -f "$count_file" ]] && count=$(cat "$count_file")
  count=$((count + 1))
  printf '%s' "$count" >"$count_file"
  if [[ -f "$BATS_TEST_TMPDIR/runs_$count.json" ]]; then
    cat "$BATS_TEST_TMPDIR/runs_$count.json"
  else
    cat "$BATS_TEST_TMPDIR/runs.json"
  fi
  exit 0
fi
if [[ "$1" == api && "$2" == -X && "$3" == POST && "$4" == repos/owner/repo/actions/runs/*/rerun ]]; then
  printf '%s\n' "$4" >>"$BATS_TEST_TMPDIR/reruns.log"
  exit "${RERUN_API_STATUS:-0}"
fi
echo "unexpected gh call: $*" >&2
exit 1
GH
  chmod +x "$GH_AUTO_MERGE_BIN" "$BATS_TEST_TMPDIR/gh"
}

@test "a blocked pull_request reports the reasons on the inspected head without querying or rerunning prior runs" {
  GATE_OUTPUT=$(jq -nc --arg sha "$SHA" '{passed:false, head_sha:$sha, reasons:[
    {category:"eligibility", detail:"disallowed commit type"},
    {category:"permission", detail:"workflow changed"}
  ]}')
  GITHUB_EVENT_NAME=pull_request GATE_STATUS=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ "$(cat "$BATS_TEST_TMPDIR/gh.log")" = "api -X POST repos/owner/repo/statuses/$SHA --input -" ]
  jq -e '
    .state == "failure" and .context == "auto-merge / reason" and
    .target_url == "https://github.com/owner/repo/actions/runs/9001" and
    (.description | length <= 140 and contains("Blocked (2)") and
      contains("eligibility") and contains("disallowed commit type") and contains("workflow changed"))
  ' "$STATUS_FILE"
}

@test "the summary appends a full reason table and keeps Markdown in filenames inside code spans" {
  echo "Previous section" >"$GITHUB_STEP_SUMMARY"
  local _filename='docs/a|b``[link](https://example.org)`.md'
  GATE_OUTPUT=$(jq -nc --arg sha "$SHA" --arg filename "$_filename" '{passed:false, head_sha:$sha, reasons:[
    {category:"permission", detail:("x" * 150 + "end " + "`" * 85 + "[link](https://example.org)")},
    {category:"behavior", detail:("changed\n" + $filename)}
  ]}')
  GITHUB_EVENT_NAME=pull_request GATE_STATUS=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ "$(head -n 1 "$GITHUB_STEP_SUMMARY")" = "Previous section" ]
  grep -Eq '^#+ .*Review gate' "$GITHUB_STEP_SUMMARY"
  grep -F 'Blocked' "$GITHUB_STEP_SUMMARY"
  grep -E '^\| *Category *\| *Detail *\|' "$GITHUB_STEP_SUMMARY"
  grep -E '^\| *:?-+:? *\| *:?-+:? *\|' "$GITHUB_STEP_SUMMARY"
  # cmark-gfm treats code delimiters longer than 80 backticks as plain text.
  grep -E '^\|.*permission.*\| `{1,80} x{150}end `{85}\[link\].*\|$' "$GITHUB_STEP_SUMMARY"
  grep -F '``` changed docs/a\|b``[link](https://example.org)`.md ```' "$GITHUB_STEP_SUMMARY"
  [ "$(grep -c '^|' "$GITHUB_STEP_SUMMARY")" -eq 4 ]
}

@test "a long block description fits on one line and retains the first reason and an ellipsis" {
  GATE_OUTPUT=$(jq -nc --arg sha "$SHA" '{passed:false, head_sha:$sha, reasons:[
    {category:"permission", detail:"workflow\nchanged\r\t\u001b\u007f\u0085\u2028here"},
    {category:"behavior", detail:("長" * 180)}
  ]}')
  GITHUB_EVENT_NAME=pull_request GATE_STATUS=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  jq -e '.description | length <= 140 and endswith("...") and contains("permission") and
    contains("workflow") and contains("here") and (test("[\u0000-\u001f\u007f-\u009f\u2028\u2029]") | not)' "$STATUS_FILE"
}

@test "a current approval reports success with the configured approver and omits an invalid run URL" {
  GITHUB_EVENT_NAME=pull_request GITHUB_RUN_ID=invalid \
    GATE_OUTPUT="$(jq -nc --arg sha "$SHA" '{passed:true, head_sha:$sha, reason:"human_approved"}')" \
    run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  jq -e '.state == "success" and (has("target_url") | not) and
    (.description | length <= 140 and contains("Passed") and contains("@furedea"))' "$STATUS_FILE"
  grep -Eq '^#+ .*Review gate' "$GITHUB_STEP_SUMMARY"
  grep -E 'Passed.*@furedea' "$GITHUB_STEP_SUMMARY"
}

@test "static eligibility reports the eligible kind without claiming human approval" {
  GITHUB_EVENT_NAME=pull_request GITHUB_STEP_SUMMARY='' \
    GATE_OUTPUT="$(jq -nc --arg sha "$SHA" '{passed:true, head_sha:$sha, reason:"auto_merge_eligible", kind:"docs"}')" \
    run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  jq -e '.state == "success" and (.description | contains("eligible") and contains("docs") and
    (contains("@furedea") | not))' "$STATUS_FILE"
}

@test "a changed pull request reports a string reason and stays blocked when posting fails" {
  GITHUB_EVENT_NAME=pull_request GATE_STATUS=1 STATUS_API_STATUS=3 \
    GATE_OUTPUT="$(jq -nc --arg sha "$SHA" '{passed:false, head_sha:$sha, reasons:["pull_changed"]}')" \
    run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::warning::"*status* ]]
  jq -e '.state == "failure" and (.description | contains("pull_changed"))' "$STATUS_FILE"
  grep -E '^\|.*pull_changed.*\|$' "$GITHUB_STEP_SUMMARY"
}

@test "a read-only token warns on status failure without failing approval or preventing reruns" {
  echo '{"workflow_runs":[{"id":99,"status":"completed","conclusion":"failure"}]}' >"$BATS_TEST_TMPDIR/runs.json"
  STATUS_API_STATUS=1 \
    GATE_OUTPUT="$(jq -nc --arg sha "$SHA" '{passed:true, head_sha:$sha, reason:"human_approved"}')" \
    run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning::"*status* ]]
  grep -E 'Passed.*@furedea' "$GITHUB_STEP_SUMMARY"
  [ "$(cat "$BATS_TEST_TMPDIR/reruns.log")" = "repos/owner/repo/actions/runs/99/rerun" ]
}

@test "a passing pull_request event does not query or rerun prior runs" {
  GITHUB_EVENT_NAME=pull_request \
    GATE_OUTPUT="{\"passed\":true,\"head_sha\":\"$SHA\"}" \
    run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(wc -l <"$BATS_TEST_TMPDIR/gh.log")" -eq 1 ]
  [ -s "$STATUS_FILE" ]
}

@test "passing pull_request_review reruns failed and cancelled pull_request runs on the same head" {
  cat >"$BATS_TEST_TMPDIR/runs.json" <<'JSON'
{"workflow_runs":[
  {"id":101,"status":"completed","conclusion":"failure"},
  {"id":102,"status":"completed","conclusion":"success"},
  {"id":103,"status":"completed","conclusion":"cancelled"}
]}
JSON
  GATE_OUTPUT="{\"passed\":true,\"head_sha\":\"$SHA\"}" \
    run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -F "runs?head_sha=$SHA&event=pull_request" "$BATS_TEST_TMPDIR/gh.log"
  [ "$(cat "$BATS_TEST_TMPDIR/reruns.log")" = $'repos/owner/repo/actions/runs/101/rerun\nrepos/owner/repo/actions/runs/103/rerun' ]
}

@test "failing pull_request_review (e.g. dismissed approval) reruns prior succeeded pull_request runs and exits non-zero" {
  cat >"$BATS_TEST_TMPDIR/runs.json" <<'JSON'
{"workflow_runs":[
  {"id":201,"status":"completed","conclusion":"success"},
  {"id":202,"status":"completed","conclusion":"failure"}
]}
JSON
  GATE_OUTPUT="{\"passed\":false,\"head_sha\":\"$SHA\"}" GATE_STATUS=1 \
    run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ "$(cat "$BATS_TEST_TMPDIR/reruns.log")" = "repos/owner/repo/actions/runs/201/rerun" ]
}

@test "waits briefly for an in-progress pull_request run before deciding whether to rerun" {
  cat >"$BATS_TEST_TMPDIR/runs_1.json" <<'JSON'
{"workflow_runs":[{"id":301,"status":"in_progress","conclusion":null}]}
JSON
  cat >"$BATS_TEST_TMPDIR/runs_2.json" <<'JSON'
{"workflow_runs":[{"id":301,"status":"completed","conclusion":"failure"}]}
JSON
  GATE_OUTPUT="{\"passed\":true,\"head_sha\":\"$SHA\"}" \
    run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/poll_count")" = "2" ]
  [ "$(cat "$BATS_TEST_TMPDIR/reruns.log")" = "repos/owner/repo/actions/runs/301/rerun" ]
}

@test "malformed CLI output fails closed without requesting any rerun" {
  GATE_OUTPUT='not-json' GATE_STATUS=0 run bash "$SCRIPT"
  [ "$status" -ne 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/gh.log" ]
}

@test "passed=false with zero CLI exit fails closed" {
  echo '{"workflow_runs":[]}' >"$BATS_TEST_TMPDIR/runs.json"
  GATE_OUTPUT="{\"passed\":false,\"head_sha\":\"$SHA\"}" GATE_STATUS=0 run bash "$SCRIPT"
  [ "$status" -ne 0 ]
}

@test "rerun API failure (e.g. fork PR read-only token) warns without failing a passing approval" {
  cat >"$BATS_TEST_TMPDIR/runs.json" <<'JSON'
{"workflow_runs":[{"id":401,"status":"completed","conclusion":"failure"}]}
JSON
  RERUN_API_STATUS=1 GATE_OUTPUT="{\"passed\":true,\"head_sha\":\"$SHA\"}" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning::"* ]]
}

@test "rerun API failure still exits non-zero when the review gate failed" {
  cat >"$BATS_TEST_TMPDIR/runs.json" <<'JSON'
{"workflow_runs":[{"id":402,"status":"completed","conclusion":"success"}]}
JSON
  RERUN_API_STATUS=1 GATE_OUTPUT="{\"passed\":false,\"head_sha\":\"$SHA\"}" GATE_STATUS=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::warning::"* ]]
}

@test "workflow run lookup failure warns without failing a passing approval" {
  RUN_LOOKUP_STATUS=1 GATE_OUTPUT="{\"passed\":true,\"head_sha\":\"$SHA\"}" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning::"* ]]
}
