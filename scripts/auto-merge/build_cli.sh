#!/usr/bin/env bash
# Build on Ubuntu and package the Nix ELF interpreter and libraries for a runner without /nix.
set -euo pipefail

readonly BUNDLE="${CLI_DIR:-${RUNNER_TEMP:?}/gh-auto-merge}"
[[ "${BUNDLE%/*}" == "${RUNNER_TEMP:?}" && "${BUNDLE##*/}" =~ ^gh-auto-merge(-[0-9a-f]{64})?$ ]]
OUTPUT=$(nix build --no-link --print-out-paths "github:furedea/agent-platform/$AGENT_PLATFORM_REV#gh-auto-merge")
readonly OUTPUT
readonly CLI="$OUTPUT/bin/gh-auto-merge"
LOADER=$(readelf -lW "$CLI" | sed -n 's/.*Requesting program interpreter: \(.*\)]/\1/p')
readonly LOADER

rm -rf -- "$BUNDLE"
mkdir -p "$BUNDLE"
cp "$CLI" "$BUNDLE/cli"
cp "$LOADER" "$BUNDLE/loader"
"$LOADER" --list "$CLI" | awk '$2 == "=>" && $3 ~ /^\// { print $3 }' |
  while IFS= read -r library; do
    cp -L "$library" "$BUNDLE/"
  done

cat >"$BUNDLE/gh-auto-merge" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
DIR=$(dirname "$0")
readonly DIR
exec "$DIR/loader" --inhibit-rpath '' --library-path "$DIR" "$DIR/cli" "$@"
WRAPPER
chmod +x "$BUNDLE/gh-auto-merge"
"$BUNDLE/gh-auto-merge" --version
