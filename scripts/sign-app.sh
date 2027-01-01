#!/usr/bin/env bash
# Signs iStats.app for release with the hardened runtime, then checks the result.
#
#   scripts/sign-app.sh path/to/iStats.app
#
# SIGN_IDENTITY  "Developer ID Application: …" for a build Apple can notarize.
#                Without it the app is signed ad hoc, and macOS warns on first launch.
set -euo pipefail

APP="${1:?Usage: $0 <path/to/iStats.app>}"
IDENTITY="${SIGN_IDENTITY:--}"
HELPER="$APP/Contents/MacOS/iStatsUpdater"

FLAGS=(--force --options runtime --sign "$IDENTITY")
if [[ "$IDENTITY" != "-" ]]; then
    FLAGS+=(--timestamp)
fi

# Inside out: the app's signature covers the helper. Signing afresh also drops the debugging
# entitlement (get-task-allow) that Xcode adds to local builds.
/usr/bin/codesign "${FLAGS[@]}" --identifier com.istats.iStatsUpdater "$HELPER"
/usr/bin/codesign "${FLAGS[@]}" "$APP"

/usr/bin/codesign --verify --deep --strict "$APP"
for binary in "$HELPER" "$APP"; do
    # Read the whole output first: grep -q would close the pipe early, and pipefail reports that as a failure.
    details="$(/usr/bin/codesign -dv "$binary" 2>&1)"
    entitlements="$(/usr/bin/codesign -d --entitlements - "$binary" 2>/dev/null)"
    if [[ ! "$details" =~ flags=[^[:space:]]*runtime ]]; then
        echo "error: $binary is missing the hardened runtime." >&2
        exit 1
    fi
    if [[ "$entitlements" == *get-task-allow* ]]; then
        echo "error: $binary still allows debugging (get-task-allow)." >&2
        exit 1
    fi
done
for arch in arm64 x86_64; do
    if ! /usr/bin/lipo "$APP/Contents/MacOS/iStats" -verify_arch "$arch"; then
        echo "error: iStats is missing $arch." >&2
        exit 1
    fi
done
echo "Signed $APP ($([[ "$IDENTITY" == "-" ]] && echo "ad hoc" || echo "$IDENTITY"))"
