#!/usr/bin/env bats
# Tests of scripts/adr-lint/check_madr_headings.sh with a fake `nix` that lists the files it would lint, so that the
# selection of ADRs by MADR_FROM is tested without Nix.

readonly SCRIPTS_DIR="$BATS_TEST_DIRNAME/../../scripts/adr-lint"

setup() {
  readonly fake_bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$fake_bin" "$BATS_TEST_TMPDIR/docs/adr"
  cat >"$fake_bin/nix" <<'SH'
#!/usr/bin/env bash
# The last argument is the glob "<dir>/*.md".
for f in ${!#}; do basename "$f"; done
SH
  # BSD mktemp ignores TMPDIR when called without a template, so give the script a directory inside the test's own.
  cat >"$fake_bin/mktemp" <<'SH'
#!/usr/bin/env bash
mkdir -p "$BATS_TEST_TMPDIR/work" && echo "$BATS_TEST_TMPDIR/work"
SH
  chmod +x "$fake_bin/nix" "$fake_bin/mktemp"
}

run_script() {
  cd "$BATS_TEST_TMPDIR" || return
  PATH="$fake_bin:$PATH" ADR_DIR=docs/adr MADR_FROM=$1 NIXPKGS_REV=rev run bash "$SCRIPTS_DIR/check_madr_headings.sh"
}

@test "only ADRs numbered at or above madr-from are checked" {
  cd "$BATS_TEST_TMPDIR" && touch docs/adr/0001_old.md docs/adr/0002_new.md docs/adr/0003_newer.md docs/adr/README.md
  run_script 2
  [ "$status" -eq 0 ]
  [[ $output == *"0002_new.md"* && $output == *"0003_newer.md"* && $output != *"0001_old.md"* ]]
}

@test "the check is skipped when no ADR qualifies" {
  cd "$BATS_TEST_TMPDIR" && touch docs/adr/0001_old.md
  run_script 2
  [ "$status" -eq 0 ]
  [[ $output == *"skipping"* ]]
}
