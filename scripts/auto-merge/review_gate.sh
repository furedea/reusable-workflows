#!/usr/bin/env bash
# Report the review gate verdict and, on pull_request_review, keep the prior pull_request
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

format_commit_status() {
  local _url=""
  if [[ "${GITHUB_RUN_ID:-}" =~ ^[0-9]+$ ]]; then
    _url="https://github.com/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
  fi

  jq -c --arg approver "$APPROVER" --arg url "$_url" '
    def description:
      if .passed then
        if .reason == "human_approved" then "Passed: approved by @\($approver)"
        elif .reason == "auto_merge_eligible" then "Passed: eligible for auto-merge (\(.kind))"
        else "Passed" end
      elif (.reasons | length) > 0 then
        .reasons | "Blocked (\(length)): " +
          (map(if type == "string" then . else "\(.category): \(.detail)" end) | join("; "))
      else "Blocked" end;

    {
      context: "auto-merge / reason",
      state: (if .passed then "success" else "failure" end),
      description: (description | gsub("[\\p{Cc}\\p{Zl}\\p{Zp}]+"; " ")
        | if length > 140 then .[:137] + "..." else . end)
    } + (if $url == "" then {} else {target_url: $url} end)
  ' <<<"$result"
}

format_step_summary() {
  # Pick the shortest unused backtick run. Even a 512-character detail cannot
  # exhaust the 80 delimiter lengths supported by cmark-gfm.
  jq -r --argjson status "$commit_status" '
    def code:
      [scan("`+")] as $runs
      | ("`" | until(IN($runs[]) | not; . + "`")) as $ticks
      | gsub("[\\p{Cc}\\p{Zl}\\p{Zp}]+"; " ") | gsub("[|]"; "\\|")
      | "\($ticks) \(.) \($ticks)";

    "\n## Review gate\n",
    if .passed then ($status.description | code)
    else
      "**Blocked** (\(.reasons | length))\n",
      "| Category | Detail |",
      "| --- | --- |",
      (.reasons[]? | if type == "string" then "| State | \(code) |"
        else "| \(.category | code) | \(.detail | code) |" end)
    end
  ' <<<"$result"
}

sync_pull_request_runs() {
  local _head_sha="$1"
  local _passed="$2"
  local _workflow_id _attempt _runs _active _run_ids _run_id
  local _had_error=0

  [[ "${GITHUB_RUN_ID:-}" =~ ^[1-9][0-9]*$ ]] || return 1
  _workflow_id=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID" --jq '.workflow_id') || return 1
  [[ "$_workflow_id" =~ ^[1-9][0-9]*$ ]] || return 1

  _attempt=1
  _runs='{"workflow_runs":[]}'
  while true; do
    _runs=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$_workflow_id/runs?head_sha=$_head_sha&event=pull_request&per_page=100") || return 1
    _active=$(jq -r '[.workflow_runs // [] | .[] | select(.status != "completed")] | length' <<<"$_runs") || return 1
    if [[ "$_active" -eq 0 || "$_attempt" -ge "$RERUN_POLL_ATTEMPTS" ]]; then
      break
    fi
    _attempt=$((_attempt + 1))
    sleep "$RERUN_POLL_SLEEP_SECONDS"
  done

  if [[ "$_passed" == true ]]; then
    _run_ids=$(jq -r '.workflow_runs // [] | .[] | select(.status == "completed" and .conclusion != "success") | .id' <<<"$_runs") || return 1
  else
    _run_ids=$(jq -r '.workflow_runs // [] | .[] | select(.status == "completed" and .conclusion == "success") | .id' <<<"$_runs") || return 1
  fi

  while IFS= read -r _run_id; do
    [[ -n "$_run_id" ]] || continue
    [[ "$_run_id" =~ ^[1-9][0-9]*$ ]] || {
      _had_error=1
      continue
    }
    if ! gh api -X POST "repos/$GITHUB_REPOSITORY/actions/runs/$_run_id/rerun" >/dev/null; then
      _had_error=1
    fi
  done <<<"$_run_ids"

  return "$_had_error"
}

commit_status=$(format_commit_status)
if ! gh api -X POST "repos/$GITHUB_REPOSITORY/statuses/$head_sha" --input - <<<"$commit_status" >/dev/null; then
  printf '::warning::Could not publish the auto-merge / reason commit status. Check statuses: write or fork token restrictions.\n'
fi
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  format_step_summary >>"$GITHUB_STEP_SUMMARY"
fi

if [[ "${GITHUB_EVENT_NAME:-}" == pull_request_review ]]; then
  if ! sync_pull_request_runs "$head_sha" "$passed"; then
    printf '::warning::Could not synchronize prior pull_request review-gate runs (for example on a fork PR with a read-only token); rerun them manually if needed.\n'
  fi
fi

if [[ "$passed" == true && "$gate_status" -eq 0 ]]; then
  exit 0
fi
if [[ "$gate_status" -ne 0 ]]; then
  exit "$gate_status"
fi
exit 1
