#!/usr/bin/env bash
# Checks that generated targets resolve to the identifiers in Config/Identifiers.xcconfig.
# Usage: scripts/ci/verify_identifiers.sh                 # build settings (any machine)
#        scripts/ci/verify_identifiers.sh path/to/App.ipa # also signed entitlements
set -euo pipefail

PROJECT="HTMLAIViewer.xcodeproj"
read_setting() { # file key
  sed -n "s/^$2 *= *//p" "$1" | head -n 1 | tr -d '[:space:]'
}
PREFIX="$(read_setting Config/Identifiers.xcconfig BUNDLE_ID_PREFIX)"
GROUP="$(read_setting Config/Identifiers.xcconfig APP_GROUP_ID)"

setting() { # target key [configuration]
  xcodebuild -project "$PROJECT" -target "$1" -configuration "${3:-Release}" -showBuildSettings \
    2>/dev/null | sed -n "s/^ *$2 = //p" | head -n 1
}

fail=0
expect() { # label actual expected
  if [[ "$2" == "$3" ]]; then
    echo "ok   $1 = $2"
  else
    echo "FAIL $1 = '$2' (expected '$3')"
    fail=1
  fi
}

expect "app bundle id" "$(setting HTMLAIViewer PRODUCT_BUNDLE_IDENTIFIER)" "$PREFIX"
expect "extension bundle id" "$(setting ShareExtension PRODUCT_BUNDLE_IDENTIFIER)" "$PREFIX.share"
expect "app group (app)" "$(setting HTMLAIViewer APP_GROUP_ID)" "$GROUP"
expect "app group (extension)" "$(setting ShareExtension APP_GROUP_ID)" "$GROUP"
expect "team" "$(setting HTMLAIViewer DEVELOPMENT_TEAM)" "$(read_setting Config/Identifiers.xcconfig DEVELOPMENT_TEAM)"
expect "deployment target" "$(setting HTMLAIViewer IPHONEOS_DEPLOYMENT_TARGET)" "26.0"
# Pro store: on with the local StoreKit file in Debug, off in distribution until the
# App Store Connect product exists (then PDF and folders stay free).
expect "pro store (Debug)" "$(setting HTMLAIViewer PRO_STORE_ENABLED Debug)" "YES"
expect "pro store (Release)" "$(setting HTMLAIViewer PRO_STORE_ENABLED Release)" "NO"

# Not needed for internal TestFlight, required for the App Store (guideline 5.1.1).
for key in PRIVACY_POLICY_URL SUPPORT_EMAIL; do
  [[ -n "$(read_setting Config/Identifiers.xcconfig "$key")" ]] || echo "WARN $key is not set"
done

if [[ $# -ge 1 ]]; then
  WORK="$(mktemp -d)"
  unzip -q "$1" -d "$WORK"
  APP="$(find "$WORK/Payload" -maxdepth 1 -name '*.app' | head -n 1)"
  for bundle in "$APP" "$APP/PlugIns/ShareExtension.appex"; do
    ents="$(codesign -d --entitlements :- "$bundle" 2>/dev/null || true)"
    if grep -q "$GROUP" <<<"$ents"; then
      echo "ok   signed entitlements contain $GROUP: $(basename "$bundle")"
    else
      echo "FAIL signed entitlements missing $GROUP: $(basename "$bundle")"
      fail=1
    fi
  done
  # Without it a tapped link to a note opens the browser, and nothing says why.
  LINKS="applinks:$(read_setting Config/Identifiers.xcconfig SHARED_NOTE_HOST)"
  ents="$(codesign -d --entitlements :- "$APP" 2>/dev/null || true)"
  if grep -qF "<string>$LINKS</string>" <<<"$ents"; then
    echo "ok   signed entitlements contain $LINKS"
  else
    echo "FAIL signed entitlements missing $LINKS"
    fail=1
  fi
fi

exit "$fail"
