#!/usr/bin/env bats
# Exercise release download, SHA-256 verification, and archive entry guards.

readonly SOURCE_SCRIPT="$BATS_TEST_DIRNAME/../../scripts/auto-merge/install_cli.sh"

setup() {
  export RUNNER_TEMP="$BATS_TEST_TMPDIR/runner-temp"
  export CLI_DIR="$RUNNER_TEMP/gh-auto-merge"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  mkdir -p "$RUNNER_TEMP" "$BATS_TEST_TMPDIR/bin"
  cat >"$BATS_TEST_TMPDIR/bin/curl" <<'CURL'
#!/usr/bin/env bash
set -euo pipefail
out=""
while (($# > 0)); do
  if [[ "$1" == "--output" ]]; then
    out="$2"
    shift 2
  else
    shift
  fi
done
[[ -n "$out" ]]
cp "${FAKE_ARCHIVE:?}" "$out"
exit "${CURL_STATUS:-0}"
CURL
  chmod +x "$BATS_TEST_TMPDIR/bin/curl"
}

make_archive() {
  local _src="$BATS_TEST_TMPDIR/src"
  local _archive="$1"
  shift
  rm -rf "$_src"
  mkdir -p "$_src"
  cat >"$_src/gh-auto-merge" <<'BIN'
#!/usr/bin/env bash
echo "gh-auto-merge test-0.7.0"
BIN
  chmod +x "$_src/gh-auto-merge"
  local _extra
  for _extra in "$@"; do
    echo "extra" >"$_src/$_extra"
  done
  tar -czf "$_archive" -C "$_src" gh-auto-merge "$@"
}

make_clean_archive() {
  local _src="$BATS_TEST_TMPDIR/src"
  local _archive="$1"
  rm -rf "$_src"
  mkdir -p "$_src"
  cat >"$_src/gh-auto-merge" <<'BIN'
#!/usr/bin/env bash
echo "gh-auto-merge test-0.7.0"
BIN
  chmod +x "$_src/gh-auto-merge"
  tar -czf "$_archive" -C "$_src" gh-auto-merge
}

script_with_digest() {
  local _digest="$1"
  local _copy="$BATS_TEST_TMPDIR/install_cli.sh"
  sed "s/^readonly GH_AUTO_MERGE_SHA256=.*/readonly GH_AUTO_MERGE_SHA256=\"$_digest\"/" \
    "$SOURCE_SCRIPT" >"$_copy"
  printf '%s\n' "$_copy"
}

# bats file_tags=stateful
@test "installs a verified release archive and runs --version" {
  local _archive="$BATS_TEST_TMPDIR/good.tar.gz"
  make_clean_archive "$_archive"
  local _digest
  _digest=$(sha256sum "$_archive" | awk '{print $1}')
  local _script
  _script=$(script_with_digest "$_digest")

  FAKE_ARCHIVE="$_archive" run bash "$_script"
  [ "$status" -eq 0 ]
  [[ "$output" == *"gh-auto-merge test-0.7.0"* ]]
  [ -x "$CLI_DIR/gh-auto-merge" ]
}

@test "a checksum mismatch fails before unpacking anything" {
  local _archive="$BATS_TEST_TMPDIR/tampered.tar.gz"
  make_clean_archive "$_archive"

  FAKE_ARCHIVE="$_archive" run bash "$SOURCE_SCRIPT"
  [ "$status" -ne 0 ]
  [ ! -e "$CLI_DIR/gh-auto-merge" ]
}

@test "an archive with unexpected entries is rejected before unpacking" {
  local _archive="$BATS_TEST_TMPDIR/extra.tar.gz"
  make_archive "$_archive" "unexpected.txt"
  local _digest
  _digest=$(sha256sum "$_archive" | awk '{print $1}')
  local _script
  _script=$(script_with_digest "$_digest")

  FAKE_ARCHIVE="$_archive" run bash "$_script"
  [ "$status" -ne 0 ]
  [ ! -e "$CLI_DIR/gh-auto-merge" ]
}

@test "a destination outside RUNNER_TEMP is rejected before downloading" {
  CLI_DIR="$BATS_TEST_TMPDIR/outside" FAKE_ARCHIVE="/nonexistent" run bash "$SOURCE_SCRIPT"
  [ "$status" -ne 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/outside" ]
}

@test "a download error fails cleanly before unpacking" {
  local _archive="$BATS_TEST_TMPDIR/good.tar.gz"
  make_clean_archive "$_archive"
  local _digest
  _digest=$(sha256sum "$_archive" | awk '{print $1}')
  local _script
  _script=$(script_with_digest "$_digest")

  CURL_STATUS=22 FAKE_ARCHIVE="$_archive" run bash "$_script"
  [ "$status" -eq 22 ]
  [ ! -e "$CLI_DIR/gh-auto-merge" ]
}
