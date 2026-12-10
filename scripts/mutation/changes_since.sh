#!/usr/bin/env bash
# Prints the files of GH_REPO that changed from COMMIT, the commit of the cached tool state, to HEAD_SHA, the pull
# request's merge commit, as `git diff --name-status` prints them relative to WORKING_DIRECTORY. The GitHub API compares
# them, because the checkout holds only the merge commit and its parents. Fails when the comparison fails, or when it may
# be incomplete: the API lists at most 300 files, on the first page.
#
# Usage: changes_since.sh <commit>
set -euo pipefail

readonly COMMIT=$1
if [[ $WORKING_DIRECTORY == . ]]; then
  PREFIX=""
else
  PREFIX="${WORKING_DIRECTORY#./}"
  PREFIX="${PREFIX%/}/"
fi
readonly PREFIX
readonly MAX_FILES=300

COMPARISON=$(gh api --paginate "repos/$GH_REPO/compare/$COMMIT...$HEAD_SHA?per_page=100" | jq -s '[.[].files[]?]')
readonly COMPARISON
if (($(jq length <<<"$COMPARISON") >= MAX_FILES)); then
  echo "::error::The comparison from $COMMIT lists $MAX_FILES files or more, so it may be incomplete" >&2
  exit 1
fi

# shellcheck disable=SC2016 # jq variables, not shell ones
jq -r --arg prefix "$PREFIX" '
  def relative: if . != null and startswith($prefix) then .[($prefix | length):] else null end;
  .[]
  | (.filename | relative) as $new
  | (.previous_filename | relative) as $old
  | if .status == "renamed" then
      if $new and $old then "R\t\($old)\t\($new)" elif $old then "D\t\($old)" elif $new then "A\t\($new)" else empty end
    elif $new == null then empty
    elif .status == "removed" then "D\t\($new)"
    elif .status == "added" then "A\t\($new)"
    else "M\t\($new)" end' <<<"$COMPARISON"
