#!/usr/bin/env bash
# Records the CI toolchain into build/tool-versions.txt (K1 report requirement).
set -uo pipefail

mkdir -p build
{
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "macOS: $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
  echo "xcode: $(xcodebuild -version | tr '\n' ' ')"
  echo "swift: $(xcrun swift --version 2>&1 | head -n 1)"
  echo "swift-format: $(xcrun swift-format --version 2>&1)"
  echo "xcodegen: $(xcodegen --version 2>&1)"
  echo "swiftlint: $(swiftlint version 2>&1)"
  echo "python: $(python3 --version 2>&1)"
  echo "simulator runtimes:"
  xcrun simctl list runtimes available | sed 's/^/  /'
} | tee build/tool-versions.txt
