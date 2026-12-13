#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "Usage: $0 <tag> <path/to/iStats.app> [output-dir]" >&2
    exit 1
fi

TAG="$1"
APP_PATH="$2"
OUT_DIR="${3:-dist}"

if [[ ! "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "error: Tag '$TAG' must match v<major>.<minor>.<patch> (optional -prerelease)." >&2
    exit 1
fi

if [[ ! -d "$APP_PATH" ]]; then
    echo "error: App bundle not found at '$APP_PATH'." >&2
    exit 1
fi

HELPER_PATH="$APP_PATH/Contents/MacOS/iStatsUpdater"
if [[ ! -x "$HELPER_PATH" ]]; then
    echo "error: Embedded helper binary missing or not executable at '$HELPER_PATH'." >&2
    exit 1
fi

INFO_PLIST="$APP_PATH/Contents/Info.plist"
EXPECTED_VERSION="${TAG#v}"
EXPECTED_CORE_VERSION="${EXPECTED_VERSION%%-*}"
ACTUAL_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO_PLIST")"

if [[ "$ACTUAL_VERSION" != "$EXPECTED_VERSION" && "$ACTUAL_VERSION" != "$EXPECTED_CORE_VERSION" ]]; then
    echo "error: CFBundleShortVersionString ($ACTUAL_VERSION) does not match tag $TAG." >&2
    exit 1
fi

if [[ -z "${UPDATE_SIGNING_PRIVATE_KEY:-}" ]]; then
    echo "error: UPDATE_SIGNING_PRIVATE_KEY environment variable is required to sign the release archive." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "$OUT_DIR"

ZIP_NAME="iStats-${TAG}.zip"
ZIP_PATH="$OUT_DIR/$ZIP_NAME"
SHA_PATH="$OUT_DIR/${ZIP_NAME}.sha256"
SIG_PATH="$OUT_DIR/${ZIP_NAME}.sig"

rm -f "$ZIP_PATH" "$SHA_PATH" "$SIG_PATH"

echo "Archiving $APP_PATH -> $ZIP_PATH..."
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

echo "Generating SHA-256 checksum -> $SHA_PATH..."
(
    cd "$OUT_DIR"
    /usr/bin/shasum -a 256 "$ZIP_NAME" > "${ZIP_NAME}.sha256"
)

echo "Signing archive with Ed25519 -> $SIG_PATH..."
TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/istats-clang-cache \
    /usr/bin/swift "$SCRIPT_DIR/ed25519-tool.swift" sign "$ZIP_PATH" "$SIG_PATH"

PUBLIC_KEY="$(/usr/libexec/PlistBuddy -c "Print :iStatsUpdatePublicKey" "$INFO_PLIST" 2>/dev/null || true)"
if [[ -n "$PUBLIC_KEY" ]]; then
    echo "Verifying archive signature against embedded Info.plist public key..."
    TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/istats-clang-cache \
        /usr/bin/swift "$SCRIPT_DIR/ed25519-tool.swift" verify "$ZIP_PATH" "$SIG_PATH" "$PUBLIC_KEY"
else
    echo "warning: iStatsUpdatePublicKey in $INFO_PLIST is empty; skipping embedded public-key sanity check." >&2
fi

echo "Packaged release artifacts in $OUT_DIR:"
ls -lh "$ZIP_PATH" "$SHA_PATH" "$SIG_PATH"
