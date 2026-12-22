#!/usr/bin/env bats
# Verify review-gate evaluation and pull_request_review rerun synchronization.
# bats file_tags=stateful

readonly SCRIPT="$BATS_TEST_DIRNAME/../../scripts/auto-merge/review_gate.sh"
readonly SHA="0123456789abcdef0123456789abcdef01234567"

setup() {
  export GITHUB_REPOSITORY=owner/repo
  export GITHUB_EVENT_NAME=pull_request_review
  export GITHUB_RUN_ID=9001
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

@test "pull_request event does not query or rerun prior runs" {
  GITHUB_EVENT_NAME=pull_request \
    GATE_OUTPUT="{\"passed\":true,\"head_sha\":\"$SHA\"}" \
    run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/gh.log" ]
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
