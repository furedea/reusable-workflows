#!/usr/bin/env bash
# Files the weekly REPORT in one Issue of GH_REPO, found by the MARKER in its body: the oldest such Issue that
# github-actions opened, open or closed. UNDETECTED survivors update it (reopening a closed one) or open it with TITLE;
# no survivors close an open one, with the report as its last body.
set -euo pipefail

readonly BOT_LOGIN='github-actions[bot]'

ISSUE=$(gh api --paginate "repos/$GH_REPO/issues?state=all&creator=$BOT_LOGIN&per_page=100" |
  jq -r -s --arg marker "$MARKER" '
    add // [] | map(select(.pull_request == null and ((.body // "") | contains($marker))))
    | min_by(.number) // empty | "\(.number) \(.state)"')
readonly ISSUE
read -r number state <<<"${ISSUE:-}"

if ((UNDETECTED > 0)); then
  if [[ -n ${number:-} ]]; then
    gh api --method PATCH "repos/$GH_REPO/issues/$number" -f state=open -F body=@- <<<"$REPORT" >/dev/null
    echo "Updated issue #$number."
  else
    gh api --method POST "repos/$GH_REPO/issues" -f title="$TITLE" -F body=@- <<<"$REPORT" >/dev/null
    echo "Opened an issue."
  fi
elif [[ ${state:-} == open ]]; then
  gh api --method PATCH "repos/$GH_REPO/issues/$number" -f state=closed -f state_reason=completed -F body=@- \
    <<<"$REPORT" >/dev/null
  echo "Closed issue #$number: no undetected mutants."
else
  echo "No undetected mutants and no open issue."
fi
