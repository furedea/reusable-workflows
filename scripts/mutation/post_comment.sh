#!/usr/bin/env bash
# Posts REPORT on pull request PR_NUMBER of GH_REPO as one comment: it updates the comment of github-actions that
# carries MARKER, or creates it.
set -euo pipefail

readonly BOT_LOGIN='github-actions[bot]'

COMMENT_ID=$(gh api --paginate "repos/$GH_REPO/issues/$PR_NUMBER/comments?per_page=100" |
  jq -r -s --arg marker "$MARKER" --arg bot "$BOT_LOGIN" '
    add // [] | map(select(.user.login == $bot and ((.body // "") | contains($marker))))
    | first | .id // empty')
readonly COMMENT_ID

if [[ -n $COMMENT_ID ]]; then
  gh api --method PATCH "repos/$GH_REPO/issues/comments/$COMMENT_ID" -F body=@- <<<"$REPORT" >/dev/null
  echo "Updated comment $COMMENT_ID."
else
  gh api --method POST "repos/$GH_REPO/issues/$PR_NUMBER/comments" -F body=@- <<<"$REPORT" >/dev/null
  echo "Created a comment."
fi
