#!/usr/bin/env bash
# MD043 over the ADRs numbered at or above MADR_FROM, with a fixed config that enables only that rule. The files are
# copied beside the config because markdownlint-cli2 would otherwise prefer the caller's nearest config.
set -euo pipefail

MADR_WORK_DIR=$(mktemp -d)
readonly MADR_WORK_DIR
cat >"$MADR_WORK_DIR/.markdownlint.yml" <<'EOF'
default: false
MD043:
  headings:
    - "?"
    - "## Context and Problem Statement"
    - "*"
    - "## Considered Options"
    - "*"
    - "## Decision Outcome"
    - "*"
EOF

count=0
for file in "$ADR_DIR"/[0-9][0-9][0-9][0-9]_*.md; do
  [[ -e $file ]] || continue
  number=$(basename "$file")
  number=$((10#${number%%_*}))
  if ((number >= MADR_FROM)); then
    cp "$file" "$MADR_WORK_DIR/"
    count=$((count + 1))
  fi
done

if ((count == 0)); then
  echo "No ADR is numbered at or above $MADR_FROM; skipping."
  exit 0
fi

nix run "github:NixOS/nixpkgs/$NIXPKGS_REV#markdownlint-cli2" -- "$MADR_WORK_DIR/*.md"
