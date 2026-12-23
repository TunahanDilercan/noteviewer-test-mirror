#!/usr/bin/env bash
# Runs the Persistence tests that need no SwiftData on Linux (or Docker on Windows).
#
#   docker run --rm -v "<repo>:/repo:ro" swift:6.3 bash /repo/scripts/ci/test_persistence_linux.sh
#
# SwiftData and the App Group container exist only on Apple platforms, so the package is
# copied without them. This is quick feedback on Windows, not a replacement for the full
# package tests on macOS (scripts/ci/test_packages.sh).
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
work="${PERSISTENCE_WORK:-$(mktemp -d)}"
sources="Packages/Persistence/Sources/Persistence"
tests="Packages/Persistence/Tests/PersistenceTests"

mkdir -p "$work"
rm -rf "$work/Core" "$work/Persistence"
mkdir -p "$work/Persistence"
cp -R "$repo/Packages/Core" "$work/Core"
rm -rf "$work/Core/.build"
cp "$repo/Packages/Persistence/Package.swift" "$work/Persistence/"

copy_portable() { # from to
  (cd "$1" && find . -name '*.swift' -print0) | while IFS= read -r -d '' file; do
    if grep -q '^import SwiftData' "$1/$file" && [[ "$file" != ./TestSupport.swift ]]; then
      echo "skipped (SwiftData): $file"
      continue
    fi
    mkdir -p "$(dirname "$2/$file")"
    cp "$1/$file" "$2/$file"
  done
}
copy_portable "$repo/$sources" "$work/Persistence/Sources/Persistence"
copy_portable "$repo/$tests" "$work/Persistence/Tests/PersistenceTests"

# Apple-only pieces inside otherwise portable files, each from its first line to the
# closing brace at the same indentation.
sed -i '/public static func appGroup(/,/^  }$/d' \
  "$work/Persistence/Sources/Persistence/Inbox/InboxService.swift"
sed -i -e '/^import SwiftData$/d' -e '/^enum TestStores {$/,/^}$/d' \
  "$work/Persistence/Tests/PersistenceTests/TestSupport.swift"

cd "$work/Persistence"
swift test "$@"
