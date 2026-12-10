#!/usr/bin/env bash
# Validates LANGUAGE before the job installs anything.
set -euo pipefail

case "$LANGUAGE" in
  python | rust | go | typescript) ;;
  *)
    echo "::error::language must be python, rust, go or typescript, not '$LANGUAGE'"
    exit 1
    ;;
esac
