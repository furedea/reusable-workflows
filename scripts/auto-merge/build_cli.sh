#!/usr/bin/env bash
# Build on Ubuntu and package the Nix ELF interpreter and libraries for a runner without /nix.
set -euo pipefail

readonly BUNDLE="$RUNNER_TEMP/gh-auto-merge"
out=$(nix build --no-link --print-out-paths "github:furedea/agent-platform/$AGENT_PLATFORM_REV#gh-auto-merge")
readonly CLI="$out/bin/gh-auto-merge"
loader=$(readelf -lW "$CLI" | sed -n 's/.*Requesting program interpreter: \(.*\)]/\1/p')

rm -rf -- "$BUNDLE"
mkdir -p "$BUNDLE"
cp "$CLI" "$BUNDLE/cli"
cp "$loader" "$BUNDLE/loader"
"$loader" --list "$CLI" | awk '$2 == "=>" && $3 ~ /^\// { print $3 }' |
  while IFS= read -r library; do
    cp -L "$library" "$BUNDLE/"
  done

cat >"$BUNDLE/gh-auto-merge" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
dir=$(dirname "$0")
exec "$dir/loader" --inhibit-rpath '' --library-path "$dir" "$dir/cli" "$@"
WRAPPER
chmod +x "$BUNDLE/gh-auto-merge"
"$BUNDLE/gh-auto-merge" --version
