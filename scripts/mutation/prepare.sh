#!/usr/bin/env bash
# Validates LANGUAGE and writes the step outputs that locate the tool state kept between the weekly run and the pull
# request runs: `state-path`, the file or directory to cache (empty for the tools that keep no state), and
# `cache-key-prefix`, unique per language and working directory.
set -euo pipefail

case "$LANGUAGE" in
  python) state_path="$WORKING_DIRECTORY/mutants" ;;
  typescript) state_path="$WORKING_DIRECTORY/reports/stryker-incremental.json" ;;
  rust | go) state_path="" ;;
  *)
    echo "::error::language must be python, rust, go or typescript, not '$LANGUAGE'"
    exit 1
    ;;
esac

# Hashed, because a working directory may contain the '-' that separates the parts of the key.
directory_hash=$(printf '%s' "$WORKING_DIRECTORY" | git hash-object --stdin)
readonly directory_hash

{
  echo "state-path=$state_path"
  echo "cache-key-prefix=mutation-$LANGUAGE-${directory_hash:0:16}-"
} >>"$GITHUB_OUTPUT"
