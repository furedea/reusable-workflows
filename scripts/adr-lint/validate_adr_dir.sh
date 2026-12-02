#!/usr/bin/env bash
# Validates ADR_DIR: every later step of adr-lint.yml uses it, and git prints repo-root-relative paths, so it must be
# one in canonical form.
set -euo pipefail

if [[ -z $ADR_DIR || $ADR_DIR == /* || $ADR_DIR == */ || $ADR_DIR == *//* || /$ADR_DIR/ == */./* || /$ADR_DIR/ == */../* ]]; then
  echo "::error::adr-dir '$ADR_DIR' must be a canonical repository-relative path such as docs/adr: not empty or absolute, no ./ or ../ component, no //, no trailing /."
  exit 1
fi
