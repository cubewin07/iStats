#!/usr/bin/env bash
# Sends a Developer ID signed iStats.app to Apple and staples the ticket to it.
#
#   scripts/notarize-app.sh path/to/iStats.app
#
# Needs an App Store Connect API key: NOTARY_KEY_PATH (.p8 file), NOTARY_KEY_ID, NOTARY_ISSUER_ID.
set -euo pipefail

APP="${1:?Usage: $0 <path/to/iStats.app>}"
: "${NOTARY_KEY_PATH:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER_ID:?}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
/usr/bin/ditto -c -k --keepParent "$APP" "$WORK/iStats.zip"
/usr/bin/xcrun notarytool submit "$WORK/iStats.zip" \
    --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" --wait
/usr/bin/xcrun stapler staple "$APP"
/usr/sbin/spctl --assess --type execute --verbose "$APP"
