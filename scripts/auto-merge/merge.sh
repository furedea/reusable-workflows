#!/usr/bin/env bash
# Finish resolving and validating the entire list before making any writes.
set -euo pipefail

if [[ -n "$PR_NUMBER" ]]; then
  [[ "$PR_NUMBER" =~ ^[1-9][0-9]*$ ]]
  candidates="[$PR_NUMBER]"
else
  associated=$(jq -ce '.workflow_run.pull_requests // [] | map(.number)' "$GITHUB_EVENT_PATH")
  jq -e 'all(.[]; type == "number" and . > 0 and floor == .)' >/dev/null <<<"$associated"
  if [[ "$associated" == '[]' ]]; then
    [[ "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]]
  fi
  open_pulls=$(gh api --paginate "repos/$GITHUB_REPOSITORY/pulls?state=open&per_page=100")
  candidates=$(jq -cs --argjson associated "$associated" --arg sha "${HEAD_SHA:-}" '
    [.[][]] as $open |
    (
      $associated
      + (if ($associated | length) == 0 then
          [$open[] | select(.head.sha == $sha) | .number] | sort
        else [] end)
      + ([$open[] | select(.draft != true) | .number] | sort)
    ) as $ordered |
    reduce $ordered[] as $n ([]; if index($n) == null then . + [$n] else . end)
  ' <<<"$open_pulls")
fi

NUMBERS=$(jq -r '.[] | if type == "number" and . > 0 and floor == . then . else error("invalid PR number") end' <<<"$candidates")
readonly NUMBERS
while IFS= read -r pr; do
  [[ -n "$pr" ]] || continue
  result=$(gh-auto-merge merge --repo "$GITHUB_REPOSITORY" --number "$pr" --config "$POLICY" --update-next-behind --json)
  printf '%s\n' "$result"
  outcome=$(jq -re '.outcome' <<<"$result")
  if [[ "$outcome" == merged ]]; then
    break
  fi
done <<<"$NUMBERS"
