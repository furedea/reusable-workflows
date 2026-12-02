#!/usr/bin/env bash
# Every ADR is a decision in force: no front matter, and a replaced ADR is deleted, so its number must stay unused.
set -euo pipefail

status=0
declare -A first_file_of_number=()

fail() {
  echo "::error file=$1::$2"
  status=1
}

shopt -s nullglob
for file in "$ADR_DIR"/*.md; do
  name=${file##*/}
  [[ $name == README.md ]] && continue

  if [[ $name =~ ^([0-9]{4})_[a-z0-9]+(_[a-z0-9]+)*\.md$ ]]; then
    number=${BASH_REMATCH[1]}
    if [[ -n ${first_file_of_number[$number]:-} ]]; then
      fail "$file" "ADR number $number is also used by ${first_file_of_number[$number]}; every ADR needs its own number."
    else
      first_file_of_number[$number]=$name
    fi
  else
    fail "$file" "The file name must be NNNN_<words>.md: four digits, an underscore, then lowercase words joined by underscores."
  fi

  IFS= read -r first_line <"$file" || true
  if [[ ${first_line%$'\r'} == --- ]]; then
    fail "$file" "ADRs have no front matter. Delete the front matter block, and delete any ADR that this one replaced (git keeps its history)."
  fi
done

# The number of an ADR path directly in the directory, or nothing.
adr_number_of() {
  local _name=${1#"$ADR_DIR"/}
  [[ $1 == "$ADR_DIR"/* && $_name =~ ^([0-9]{4})_[^/]*\.md$ ]] && echo "${BASH_REMATCH[1]}"
}

# A number that any ADR ever had in the history of the base commit is taken, even when its file was deleted
# (--full-history also follows a side branch that added and deleted an ADR before it was merged). A rename that
# keeps the number is not a reuse, with a high similarity threshold so that an ADR sharing only the MADR skeleton with the
# deleted one is not taken for it; a deletion together with an addition of other content is.
if [[ -n ${BASE_SHA:-} ]]; then
  declare -A number_used_in_history=()
  while IFS= read -r path; do
    number=$(adr_number_of "$path") && number_used_in_history[$number]=1
  done < <(git -c core.quotePath=false log "$BASE_SHA" --full-history --no-renames --name-only --format= -- "$ADR_DIR")

  while IFS=$'\t' read -r kind first second; do
    case $kind in
      A) path=$first old_number= ;;
      R*) path=$second old_number=$(adr_number_of "$first") || old_number= ;;
      *) continue ;;
    esac
    number=$(adr_number_of "$path") || continue
    [[ $number == "$old_number" ]] && continue
    if [[ -n ${number_used_in_history[$number]:-} ]]; then
      fail "$path" "ADR number $number was used by an ADR in the history of the base commit; a deleted number is never reused. Use the next unused number."
    fi
  done < <(git -c core.quotePath=false diff -M90% --name-status --diff-filter=AR "$BASE_SHA" HEAD -- "$ADR_DIR")
fi

exit "$status"
