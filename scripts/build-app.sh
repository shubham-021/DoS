#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="debug"
if [[ "${1:-}" == "--release" ]]; then
  CONFIG="release"
fi

mkdir -p "$ROOT_DIR/.build/tmp" "$ROOT_DIR/.build/clang-cache" "$ROOT_DIR/.build/spm-cache"
export TMPDIR="$ROOT_DIR/.build/tmp"
export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/clang-cache"

echo "Building DoS ($CONFIG)..."
swift build \
  --package-path "$ROOT_DIR" \
  -c "$CONFIG" \
  --disable-sandbox \
  --manifest-cache local \
  --cache-path "$ROOT_DIR/.build/spm-cache" \
  -Xswiftc -module-cache-path -Xswiftc "$ROOT_DIR/.build/clang-cache"

BIN_DIR="$(swift build \
  --package-path "$ROOT_DIR" \
  -c "$CONFIG" \
  --disable-sandbox \
  --manifest-cache local \
  --cache-path "$ROOT_DIR/.build/spm-cache" \
  --show-bin-path)"
BIN_PATH="$BIN_DIR/DoS"
APP_BUNDLE="$ROOT_DIR/.build/DoS.app"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/DoS"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
printf "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

SIGN_ID="${CODESIGN_IDENTITY:--}"
codesign --force --deep --sign "$SIGN_ID" --identifier "com.dos.app" "$APP_BUNDLE"

echo "Built and signed: $APP_BUNDLE"
echo "Run with: open \"$APP_BUNDLE\""
