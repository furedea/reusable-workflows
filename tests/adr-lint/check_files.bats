#!/usr/bin/env bats
# Tests of the "Check ADR files" step of adr-lint.yml: each condition has a passing and a failing case.

setup() {
  local _workflow="$BATS_TEST_DIRNAME/../../.github/workflows/adr-lint.yml"
  awk '
    $0 ~ /^      - name: Check ADR files$/ { in_step = 1; next }
    in_step && /^        run: \|$/ { in_run = 1; next }
    in_run && /^          / { sub(/^          /, ""); print; next }
    in_run && /^$/ { print; next }
    in_run { exit }
  ' "$_workflow" > "$BATS_TEST_TMPDIR/step.sh"
  [[ -s $BATS_TEST_TMPDIR/step.sh ]]

  readonly repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo/docs/adr"
  git -C "$repo" init -q -b main
  git -C "$repo" config user.name test
  git -C "$repo" config user.email test@example.com
}

write_adr() { printf '# Title\n\nBody.\n' > "$repo/docs/adr/$1"; }
commit_all() { git -C "$repo" add -A && git -C "$repo" commit -q -m "$1"; }
head_sha() { git -C "$repo" rev-parse HEAD; }

# run_step <BASE_SHA> [ADR_DIR]: sets $status and $output
run_step() {
  cd "$repo" || return
  ADR_DIR=${2:-docs/adr} BASE_SHA=${1:-} run bash -e -o pipefail "$BATS_TEST_TMPDIR/step.sh"
}

@test "valid ADRs and README pass" {
  write_adr 0001_first.md; write_adr 0002_second.md
  printf '# ADRs\n' > "$repo/docs/adr/README.md"
  run_step
  [ "$status" -eq 0 ]
}

@test "invalid file names fail" {
  write_adr 0001_first.md; write_adr ADR-2_x.md; write_adr 1_short.md; write_adr 0003_Upper.md; write_adr 0004-hyphen.md
  run_step
  [ "$status" -ne 0 ]
  for name in ADR-2_x.md 1_short.md 0003_Upper.md 0004-hyphen.md; do [[ $output == *"$name"* ]]; done
  [[ $output != *"0001_first.md"* ]]
}

@test "duplicate number fails" {
  write_adr 0001_first.md; write_adr 0001_other.md; write_adr 0002_second.md
  run_step
  [ "$status" -ne 0 ]
  [[ $output == *"0001_first.md"* && $output == *"0001_other.md"* ]]
  [[ $output != *"0002_second.md"* ]]
}

@test "front matter fails, including CRLF" {
  write_adr 0001_first.md
  printf -- '---\nstatus: accepted\n---\n\n# Title\n' > "$repo/docs/adr/0002_front_matter.md"
  printf -- '---\r\nstatus: accepted\r\n---\r\n' > "$repo/docs/adr/0003_crlf.md"
  run_step
  [ "$status" -ne 0 ]
  [[ $output == *"0002_front_matter.md"* && $output == *"0003_crlf.md"* && $output == *"Delete the front matter"* ]]
}

@test "a thematic break that is not the first line passes" {
  printf 'Body with a rule below.\n\n---\n' > "$repo/docs/adr/0001_rule_not_first.md"
  run_step
  [ "$status" -eq 0 ]
}

@test "PR adds an unused number" {
  write_adr 0001_first.md; write_adr 0002_old.md; commit_all add
  git -C "$repo" rm -q docs/adr/0002_old.md; commit_all "delete 0002"
  local _base; _base=$(head_sha)
  write_adr 0003_new.md; commit_all "add 0003"
  run_step "$_base"
  [ "$status" -eq 0 ]
}

@test "PR renames an ADR but keeps the number" {
  write_adr 0001_first.md; write_adr 0003_new.md; commit_all add
  local _base; _base=$(head_sha)
  git -C "$repo" mv docs/adr/0003_new.md docs/adr/0003_renamed.md; commit_all rename
  run_step "$_base"
  [ "$status" -eq 0 ]
}

@test "PR reuses a deleted number" {
  write_adr 0001_first.md; write_adr 0002_old.md; commit_all add
  git -C "$repo" rm -q docs/adr/0002_old.md; commit_all "delete 0002"
  local _base; _base=$(head_sha)
  write_adr 0002_reused.md; commit_all "reuse 0002"
  run_step "$_base"
  [ "$status" -ne 0 ]
  [[ $output == *"0002_reused.md"* && $output == *"never reused"* ]]
}

@test "reuse is not checked without a base (push)" {
  write_adr 0001_first.md; write_adr 0002_old.md; commit_all add
  git -C "$repo" rm -q docs/adr/0002_old.md; commit_all "delete 0002"
  write_adr 0002_reused.md; commit_all "reuse 0002"
  run_step ""
  [ "$status" -eq 0 ]
}

@test "PR reuses a number whose file was renamed before deletion" {
  write_adr 0001_first.md; write_adr 0002_old.md; commit_all add
  git -C "$repo" mv docs/adr/0002_old.md docs/adr/0002_renamed.md; commit_all rename
  git -C "$repo" rm -q docs/adr/0002_renamed.md; commit_all delete
  local _base; _base=$(head_sha)
  write_adr 0002_again.md; commit_all reuse
  run_step "$_base"
  [ "$status" -ne 0 ]
  [[ $output == *"0002_again.md"* ]]
}

@test "PR adds a new number next to existing ones" {
  write_adr 0001_first.md; commit_all add
  local _base; _base=$(head_sha)
  write_adr 0002_second.md; commit_all more
  run_step "$_base"
  [ "$status" -eq 0 ]
}

@test "all violations are reported, not only the first" {
  write_adr 0001_first.md; write_adr 0001_dup.md
  printf -- '---\nstatus: x\n---\n' > "$repo/docs/adr/0002_second.md"
  run_step
  [ "$status" -ne 0 ]
  [[ $output == *"0001_dup.md"* && $output == *"0002_second.md"* ]]
}

@test "PR renumbers an ADR to a deleted number" {
  write_adr 0002_old.md; write_adr 0003_current.md; commit_all add
  git -C "$repo" rm -q docs/adr/0002_old.md; commit_all "delete 0002"
  local _base; _base=$(head_sha)
  git -C "$repo" mv docs/adr/0003_current.md docs/adr/0002_current.md; commit_all renumber
  run_step "$_base"
  [ "$status" -ne 0 ]
  [[ $output == *"0002_current.md"* ]]
}

@test "reuse is detected whatever way adr-dir is written" {
  write_adr 0001_first.md; write_adr 0002_old.md; commit_all add
  git -C "$repo" rm -q docs/adr/0002_old.md; commit_all "delete 0002"
  local _base; _base=$(head_sha)
  write_adr 0002_reused.md; commit_all "reuse 0002"
  local _adr_dir
  for _adr_dir in ./docs/adr docs//adr docs/adr/ docs/./adr docs/x/../adr "$repo/docs/adr"; do
    run_step "$_base" "$_adr_dir"
    [ "$status" -ne 0 ]
    [[ $output == *"0002_reused.md"* ]]
  done
}

@test "a directory name with regex metacharacters is matched literally" {
  mkdir -p "$repo/docs/a+b"
  printf '# T\n' > "$repo/docs/a+b/0001_old.md"; commit_all add
  git -C "$repo" rm -q docs/a+b/0001_old.md; commit_all delete
  local _base; _base=$(head_sha)
  mkdir -p "$repo/docs/a+b"
  printf '# T\n' > "$repo/docs/a+b/0001_reused.md"; commit_all reuse
  run_step "$_base" docs/a+b
  [ "$status" -ne 0 ]
}

@test "PR deletes an ADR and adds an unrelated one with the same number" {
  printf '# Old\n\nThe old decision, in its own words.\n' > "$repo/docs/adr/0005_old.md"; commit_all add
  local _base; _base=$(head_sha)
  git -C "$repo" rm -q docs/adr/0005_old.md
  mkdir -p "$repo/docs/adr"
  printf '# Other\n\nAn entirely different decision with other content.\n' > "$repo/docs/adr/0005_other.md"; commit_all swap
  run_step "$_base"
  [ "$status" -ne 0 ]
  [[ $output == *"0005_other.md"* ]]
}

@test "a number added and deleted on a merged side branch is still taken" {
  write_adr 0001_first.md; commit_all add
  git -C "$repo" checkout -q -b side
  write_adr 0002_side.md; commit_all "add 0002"
  git -C "$repo" rm -q docs/adr/0002_side.md; commit_all "delete 0002"
  git -C "$repo" checkout -q main
  write_adr 0003_main.md; commit_all "main work"
  git -C "$repo" merge -q --no-ff -m merge side
  local _base; _base=$(head_sha)
  write_adr 0002_again.md; commit_all reuse
  run_step "$_base"
  [ "$status" -ne 0 ]
  [[ $output == *"0002_again.md"* ]]
}

@test "ADRs at the repository root are checked with adr-dir ." {
  printf '# T\n' > "$repo/0001_old.md"; printf '# T\n' > "$repo/0002_keep.md"; commit_all add
  git -C "$repo" rm -q 0001_old.md; commit_all delete
  local _base; _base=$(head_sha)
  printf '# T\n' > "$repo/0001_reused.md"; commit_all reuse
  run_step "$_base" .
  [ "$status" -ne 0 ]
  [[ $output == *"0001_reused.md"* ]]
}

@test "a replacement ADR that shares the MADR skeleton with the deleted one is a reuse" {
  local _skeleton=$'## Context and Problem Statement\n\nText.\n\n## Considered Options\n\n- A\n- B\n\n## Decision Outcome\n\nChosen option: A.\n'
  printf '# Use alpha for storage\n\n%s' "$_skeleton" > "$repo/docs/adr/0005_old.md"; commit_all add
  local _base; _base=$(head_sha)
  git -C "$repo" rm -q docs/adr/0005_old.md
  mkdir -p "$repo/docs/adr"
  printf '# Adopt beta for the queue\n\n%s' "$_skeleton" > "$repo/docs/adr/0005_new.md"; commit_all swap
  run_step "$_base"
  [ "$status" -ne 0 ]
  [[ $output == *"0005_new.md"* ]]
}
