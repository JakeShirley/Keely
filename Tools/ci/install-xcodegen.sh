#!/bin/bash
# Installs a pinned XcodeGen release (GitHub's macOS images don't ship it).
set -euo pipefail
version="${1:?usage: install-xcodegen.sh <version>}"
if command -v xcodegen >/dev/null && grep -q "$version" <<<"$(xcodegen --version)"; then
  exit 0
fi
dir="${RUNNER_TEMP:-/tmp}/xcodegen-$version"
curl -fsSL "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip" -o "$dir.zip"
rm -rf "$dir" && unzip -q "$dir.zip" -d "$dir"
echo "$dir/xcodegen/bin" >> "${GITHUB_PATH:-/dev/null}"
"$dir/xcodegen/bin/xcodegen" --version
