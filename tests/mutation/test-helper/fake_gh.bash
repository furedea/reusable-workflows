# A fake `gh` on PATH. A paginated `gh api` call is appended to $BATS_TEST_TMPDIR/paginated and prints the JSON in
# $BATS_TEST_TMPDIR/listing (`[]` when the file is absent); every other call is appended to $BATS_TEST_TMPDIR/calls, with
# the body that it reads from stdin to $BATS_TEST_TMPDIR/body. Every call fails while $BATS_TEST_TMPDIR/gh_fails exists.

install_fake_gh() {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat >"$BATS_TEST_TMPDIR/bin/gh" <<'SH'
#!/usr/bin/env bash
[[ ! -e $BATS_TEST_TMPDIR/gh_fails ]] || exit 1
if [[ " $* " == *" --paginate "* ]]; then
  echo "$*" >>"$BATS_TEST_TMPDIR/paginated"
  cat "$BATS_TEST_TMPDIR/listing" 2>/dev/null || echo '[]'
  exit 0
fi
echo "$*" >>"$BATS_TEST_TMPDIR/calls"
if [[ " $* " == *"body=@-"* ]]; then
  cat >"$BATS_TEST_TMPDIR/body"
fi
SH
  chmod +x "$BATS_TEST_TMPDIR/bin/gh"
  # Deliberately global: the test that calls this function runs the script under test with this PATH.
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

calls() {
  cat "$BATS_TEST_TMPDIR/calls" 2>/dev/null || true
}
