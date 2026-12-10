#!/usr/bin/env bash
# Prints the Markdown body of the weekly Issue (MODE full) or of the pull request comment (MODE diff) from a result of
# collect_undetected.sh or select_relevant.sh. The body starts with MARKER, by which the next run finds it again.
# TOOL_STATUS is the status of run_tool.sh; BASELINE (`found`, `missing` or `discarded`) tells a diff run of python or
# typescript whether the weekly state was restored and used.
#
# Usage: render_report.sh <result.json>
set -euo pipefail

readonly RESULT=$1
readonly MAX_LISTED=200
readonly MAX_MUTANT_LENGTH=120
# GitHub rejects an Issue or comment body longer than 65536 characters; the rest of the body is far shorter.
readonly MAX_LISTING_LENGTH=50000

function tool_name() {
  case "$LANGUAGE" in
    python) echo mutmut ;;
    rust) echo cargo-mutants ;;
    go) echo gremlins ;;
    typescript) echo StrykerJS ;;
  esac
}

function scope() {
  local _tool
  _tool=$(tool_name)
  case "$LANGUAGE:${BASELINE:-}" in
    rust:*) echo "cargo-mutants mutated only the code that this pull request changes (\`--in-diff\`)." ;;
    go:*) echo "gremlins mutated only the code that this pull request changes (\`--diff\`)." ;;
    *:found)
      echo "$_tool reused the weekly run's results and re-tested the code that this pull request changes or whose" \
        "tests it changes. Listed: the undetected mutants in the files that it changes, and those whose status differs" \
        "from the weekly run."
      ;;
    *:discarded)
      echo "Files changed since the weekly run, in this pull request or merged before it, which its state cannot" \
        "follow (such as a helper module of the tests, or a file that is not code, like a snapshot or the lock file)," \
        "so $_tool tested every mutant. Listed: the undetected mutants in the files that this pull request changes," \
        "and those whose status differs from the weekly run."
      ;;
    *)
      echo "No weekly result was found in the cache, so $_tool tested every mutant. Listed: the undetected mutants in" \
        "the files that this pull request changes."
      ;;
  esac
}

function print_failure() {
  if ((TOOL_STATUS != 0)); then
    printf '> [!WARNING]\n> %s exited with status %s, so the result below is incomplete or missing. See the run log.\n\n' \
      "$(tool_name)" "$TOOL_STATUS"
  fi
}

function print_counts() {
  jq -r 'if .counts == [] then "No mutants were tested." else
    "| Status | Mutants |\n| --- | ---: |\n" + (.counts | map("| \(.status) | \(.count) |") | join("\n")) end' "$RESULT"
  echo
}

function print_undetected() {
  local _total _listing _listed _fence
  _total=$(jq '.undetected | length' "$RESULT")
  if ((_total == 0)); then
    echo "No undetected mutants."
    return
  fi
  _listing=$(jq -r --argjson max "$MAX_LISTED" --argjson width "$MAX_MUTANT_LENGTH" --argjson budget "$MAX_LISTING_LENGTH" '
    def cut: if length > $width then .[:$width] + "…" else . end;
    foreach (.undetected[:$max][] | "\(.file):\(.line):\(.column) \(.mutant | cut) (\(.status))") as $line
      (0; . + ($line | length) + 1; select(. <= $budget) | $line)' "$RESULT")
  _listed=$(grep -c '' <<<"$_listing" || true)
  # A fence longer than any run of backticks in the listing, so that no mutant can close it.
  _fence=$(grep -o '`*' <<<"$_listing" | awk 'length > max { max = length } END { n = max < 3 ? 3 : max + 1;
    while (n-- > 0) printf "`" }')
  printf '%stext\n%s\n%s\n' "$_fence" "$_listing" "$_fence"
  if ((_total > _listed)); then
    printf '\n…and %d more.\n' "$((_total - _listed))"
  fi
}

function print_full() {
  printf '## Surviving mutants: %s\n\n' "$LANGUAGE"
  printf "Weekly mutation testing of \`%s\` with %s ([run](%s)).\n\n" "$WORKING_DIRECTORY" "$(tool_name)" "$RUN_URL"
  print_failure
  print_counts
  printf '### Undetected mutants (%s)\n\n' "$(jq '.undetected | length' "$RESULT")"
  print_undetected
}

function print_diff() {
  local _omitted
  printf '## Mutation testing: %s\n\n' "$LANGUAGE"
  printf "Mutation testing of \`%s\` for this pull request ([run](%s)). %s\n\n" "$WORKING_DIRECTORY" "$RUN_URL" "$(scope)"
  print_failure
  print_counts
  printf '### Undetected mutants in this pull request (%s)\n\n' "$(jq '.undetected | length' "$RESULT")"
  print_undetected
  _omitted=$(jq '.omitted // 0' "$RESULT")
  if ((_omitted > 0)); then
    printf "\n%s other undetected mutants are outside this pull request's changes; the weekly Issue lists them.\n" \
      "$_omitted"
  fi
}

echo "$MARKER"
echo
case "$MODE" in
  full) print_full ;;
  diff) print_diff ;;
esac
