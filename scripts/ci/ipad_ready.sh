#!/usr/bin/env bash
# Succeeds only when the iPhone step left test products to run on iPad
# (`xcodebuild test-without-building`). A failed build has none: iPad is not started.
set -uo pipefail

PRODUCTS=build/DerivedData/Build/Products
if ls "$PRODUCTS"/*.xctestrun >/dev/null 2>&1 &&
  [ -d "$PRODUCTS/Debug-iphonesimulator/HTMLAIViewer.app" ]; then
  echo "iPad: test products found"
  exit 0
fi
echo "error: no test products from the iPhone build; iPad tests not started" >&2
exit 1
