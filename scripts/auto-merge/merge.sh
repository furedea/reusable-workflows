#!/usr/bin/env bash
# Finish resolving and validating the entire list before making any writes.
set -euo pipefail

if [[ -n "$PR_NUMBER" ]]; then
  [[ "$PR_NUMBER" =~ ^[1-9][0-9]*$ ]]
  candidates="[$PR_NUMBER]"
else
  candidates=$(jq -ce '.workflow_run.pull_requests // [] | map(.number)' "$GITHUB_EVENT_PATH")
  if [[ "$candidates" == '[]' ]]; then
    [[ "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]]
    candidates=$(gh api --paginate "repos/$GITHUB_REPOSITORY/pulls?state=open&per_page=100" |
      jq -cs --arg sha "$HEAD_SHA" '[.[][] | select(.head.sha == $sha) | .number]')
  fi
fi

NUMBERS=$(jq -r '.[] | if type == "number" and . > 0 and floor == . then . else error("invalid PR number") end' <<<"$candidates")
readonly NUMBERS
while IFS= read -r pr; do
  [[ -n "$pr" ]] || continue
  gh-auto-merge merge --repo "$GITHUB_REPOSITORY" --number "$pr" --config "$POLICY" --update-next-behind --json
done <<<"$NUMBERS"
