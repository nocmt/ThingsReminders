#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="ThingsReminders"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
DO_BUILD=0
OUTPUT_PATH=""

usage() {
  cat <<USAGE
Usage: $(basename "$0") [options]

Options:
  --build          Rebuild $APP_NAME.app via scripts/build-app.sh first
  --output <path>  Custom output DMG path
  -h, --help       Show this help message
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --build)
      DO_BUILD=1
      shift
      ;;
    --output)
      if [[ $# -lt 2 ]]; then
        echo "ERROR: --output requires a path" >&2
        exit 1
      fi
      OUTPUT_PATH="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "$DO_BUILD" -eq 1 || ! -d "$APP_BUNDLE" ]]; then
  echo "==> Building $APP_NAME.app..."
  "$ROOT_DIR/scripts/build-app.sh"
fi

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "ERROR: App bundle not found at $APP_BUNDLE" >&2
  exit 1
fi

echo "==> Verifying code signature..."
codesign --verify --deep --strict "$APP_BUNDLE"

PLIST_PATH="$APP_BUNDLE/Contents/Info.plist"
VERSION="1.0.0"
if [[ -f "$PLIST_PATH" ]]; then
  DETECTED_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST_PATH" 2>/dev/null || true)"
  if [[ -n "$DETECTED_VERSION" ]]; then
    VERSION="$DETECTED_VERSION"
  fi
fi

if [[ -n "$OUTPUT_PATH" ]]; then
  DMG_PATH="$OUTPUT_PATH"
else
  DMG_PATH="$BUILD_DIR/${APP_NAME}-${VERSION}.dmg"
fi

mkdir -p "$(dirname "$DMG_PATH")"
rm -f "$DMG_PATH"

STAGE_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

echo "==> Staging bundle and Applications link..."
ditto "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> Creating compressed DMG at $DMG_PATH..."
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

echo "==> Verifying DMG integrity..."
hdiutil verify "$DMG_PATH"

echo "==> DMG ready:"
ls -lh "$DMG_PATH"
shasum -a 256 "$DMG_PATH"
