#!/usr/bin/env bash
# Evaluate the review gate and, on pull_request_review, keep the prior pull_request
# check run on the same head SHA in sync by rerunning disagreeing completed runs.
set -euo pipefail

[[ -n "${GITHUB_REPOSITORY:-}" ]]
[[ "${PR_NUMBER:-}" =~ ^[1-9][0-9]*$ ]]
[[ -n "${POLICY:-}" ]]
[[ -n "${APPROVER:-}" ]]

readonly GH_AUTO_MERGE_BIN="${GH_AUTO_MERGE_BIN:-${RUNNER_TEMP:?}/gh-auto-merge/gh-auto-merge}"
readonly RERUN_POLL_ATTEMPTS="${RERUN_POLL_ATTEMPTS:-10}"
readonly RERUN_POLL_SLEEP_SECONDS="${RERUN_POLL_SLEEP_SECONDS:-3}"

set +e
result=$("$GH_AUTO_MERGE_BIN" review-gate --repo "$GITHUB_REPOSITORY" \
  --number "$PR_NUMBER" --config "$POLICY" --approver "$APPROVER" --json)
gate_status=$?
set -e
printf '%s\n' "$result"

passed=$(jq -re 'if (.passed | type) == "boolean" then (.passed | tostring) else error("missing passed") end' <<<"$result")
head_sha=$(jq -re 'if (.head_sha | type) == "string" then .head_sha else error("missing head_sha") end' <<<"$result")
[[ "$head_sha" =~ ^[0-9a-f]{40}$ ]]

if [[ "${GITHUB_EVENT_NAME:-}" == pull_request_review ]]; then
  [[ "${GITHUB_RUN_ID:-}" =~ ^[1-9][0-9]*$ ]]
  workflow_id=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID" --jq '.workflow_id')
  [[ "$workflow_id" =~ ^[1-9][0-9]*$ ]]

  attempt=1
  runs='{"workflow_runs":[]}'
  while true; do
    runs=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$workflow_id/runs?head_sha=$head_sha&event=pull_request&per_page=100")
    active=$(jq -r '[.workflow_runs // [] | .[] | select(.status != "completed")] | length' <<<"$runs")
    if [[ "$active" -eq 0 || "$attempt" -ge "$RERUN_POLL_ATTEMPTS" ]]; then
      break
    fi
    attempt=$((attempt + 1))
    sleep "$RERUN_POLL_SLEEP_SECONDS"
  done

  if [[ "$passed" == true ]]; then
    run_ids=$(jq -r '.workflow_runs // [] | .[] | select(.status == "completed" and .conclusion != "success") | .id' <<<"$runs")
  else
    run_ids=$(jq -r '.workflow_runs // [] | .[] | select(.status == "completed" and .conclusion == "success") | .id' <<<"$runs")
  fi

  while IFS= read -r run_id; do
    [[ -n "$run_id" ]] || continue
    [[ "$run_id" =~ ^[1-9][0-9]*$ ]]
    gh api -X POST "repos/$GITHUB_REPOSITORY/actions/runs/$run_id/rerun" >/dev/null
  done <<<"$run_ids"
fi

if [[ "$passed" == true && "$gate_status" -eq 0 ]]; then
  exit 0
fi
if [[ "$gate_status" -ne 0 ]]; then
  exit "$gate_status"
fi
exit 1
