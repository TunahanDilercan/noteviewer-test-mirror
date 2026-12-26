#!/usr/bin/env bash
# Selects the Xcode everything is tested with. The signed build uses the same version;
# scripts/release_check.py compares the two.
# Apple raises the lowest accepted SDK every spring: read docs/29 before the autumn.
# Usage: scripts/ci/select_xcode.sh
set -euo pipefail

VERSION=27.2

app="/Applications/Xcode_$VERSION.app"
if [[ ! -d "$app" ]]; then
  echo "error: Xcode $VERSION is not on this machine:" >&2
  ls -d /Applications/Xcode*.app >&2
  exit 1
fi
sudo xcode-select -s "$app"
xcodebuild -version
