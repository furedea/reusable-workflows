#!/usr/bin/env bash
# Download and verify the pinned immutable gh-auto-merge static Linux binary.
set -euo pipefail

readonly AGENT_PLATFORM_TAG="v0.7.1"
readonly GH_AUTO_MERGE_ASSET="gh-auto-merge-x86_64-unknown-linux-musl.tar.gz"
readonly GH_AUTO_MERGE_SHA256="dddb7531c0303922121389059458f68c3a083949a042eb3a0439a409dea48959"
readonly RELEASE_URL="https://github.com/furedea/agent-platform/releases/download/${AGENT_PLATFORM_TAG}/${GH_AUTO_MERGE_ASSET}"

readonly BUNDLE="${CLI_DIR:-${RUNNER_TEMP:?}/gh-auto-merge}"
[[ "${BUNDLE%/*}" == "${RUNNER_TEMP:?}" && "${BUNDLE##*/}" =~ ^gh-auto-merge(-[0-9a-f]{64})?$ ]]

TMPDIR_DL=$(mktemp -d "${RUNNER_TEMP:?}/gh-auto-merge-dl.XXXXXX")
readonly TMPDIR_DL
trap 'rm -rf -- "$TMPDIR_DL"' EXIT

readonly ARCHIVE="$TMPDIR_DL/$GH_AUTO_MERGE_ASSET"
curl --proto '=https' --tlsv1.2 --fail --silent --show-error --location --retry 3 \
  --output "$ARCHIVE" "$RELEASE_URL"

printf '%s  %s\n' "$GH_AUTO_MERGE_SHA256" "$ARCHIVE" | sha256sum -c -

ENTRIES=$(tar -tzf "$ARCHIVE")
readonly ENTRIES
[[ "$ENTRIES" == "gh-auto-merge" ]]

rm -rf -- "$BUNDLE"
mkdir -p "$BUNDLE"
tar -xzf "$ARCHIVE" -C "$BUNDLE" gh-auto-merge
chmod 755 "$BUNDLE/gh-auto-merge"
"$BUNDLE/gh-auto-merge" --version
