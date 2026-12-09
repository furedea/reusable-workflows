#!/usr/bin/env bash
# Posts REPORT on pull request PR_NUMBER of GH_REPO as one comment: it updates the comment of github-actions that
# carries MARKER, or creates it.
set -euo pipefail

readonly BOT_LOGIN='github-actions[bot]'

comment_id=$(gh api --paginate "repos/$GH_REPO/issues/$PR_NUMBER/comments?per_page=100" |
  jq -r -s --arg marker "$MARKER" --arg bot "$BOT_LOGIN" '
    add // [] | map(select(.user.login == $bot and ((.body // "") | contains($marker))))
    | first | .id // empty')
readonly comment_id

if [[ -n $comment_id ]]; then
  gh api --method PATCH "repos/$GH_REPO/issues/comments/$comment_id" -F body=@- <<<"$REPORT" >/dev/null
  echo "Updated comment $comment_id."
else
  gh api --method POST "repos/$GH_REPO/issues/$PR_NUMBER/comments" -F body=@- <<<"$REPORT" >/dev/null
  echo "Created a comment."
fi
