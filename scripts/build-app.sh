#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="ThingsReminders"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"

BUILD_CONFIG="release"
SIGN_IDENTITY=""
BUNDLE_ID="com.local.ThingsReminders"
VERSION_FILE="$ROOT_DIR/VERSION"
EXPLICIT_VERSION=""
BUMP_KIND="patch"
BUMP_EXPLICIT=0
NO_BUMP=0
SKIP_ICON=0
INSTALL_APP=0
RUN_TESTS=0

usage() {
  cat <<'USAGE'
Usage: scripts/build-app.sh [options]

Options:
  --debug                 Build debug configuration
  --release               Build release configuration (default)
  --sign-identity <id>    Code signing identity name or SHA-1 hash
  --bundle-id <id>        CFBundleIdentifier (default: com.local.ThingsReminders)
  --version <ver>         Set explicit CFBundleShortVersionString (updates VERSION unless --no-bump)
  --bump <kind>           Auto-bump component: patch (default), minor, or major
  --no-bump               Build current VERSION without advancing or writing VERSION
  --skip-icon             Skip regenerating AppIcon.icns (preserves existing icon if present)
  --install               Copy built .app bundle to /Applications
  --test                  Run scripts/test.sh before building
  -h, --help              Show this help message and exit
USAGE
}

read_current_version() {
  if [[ -f "$VERSION_FILE" ]]; then
    local raw=""
    raw="$(tr -d '[:space:]' < "$VERSION_FILE")"
    raw="${raw#v}"
    raw="${raw#V}"
    if [[ -n "$raw" ]]; then
      printf '%s' "$raw"
      return 0
    fi
  fi
  printf '1.0.0'
}

bump_semver() {
  local ver="$1"
  local kind="$2"
  local core="${ver%%-*}"
  core="${core%%+*}"
  if [[ ! "$core" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    echo "ERROR: Cannot bump version '$ver' (expected MAJOR.MINOR.PATCH)" >&2
    exit 1
  fi
  local major=$((10#${BASH_REMATCH[1]}))
  local minor=$((10#${BASH_REMATCH[2]}))
  local patch=$((10#${BASH_REMATCH[3]}))
  case "$kind" in
    patch)
      patch=$((patch + 1))
      ;;
    minor)
      minor=$((minor + 1))
      patch=0
      ;;
    major)
      major=$((major + 1))
      minor=0
      patch=0
      ;;
    *)
      echo "ERROR: Invalid --bump value '$kind' (expected: patch, minor, or major)" >&2
      exit 1
      ;;
  esac
  printf '%d.%d.%d' "$major" "$minor" "$patch"
}

extract_bundle_version() {
  local ver="$1"
  local core="${ver%%-*}"
  core="${core%%+*}"
  if [[ "$core" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    printf '%d.%d.%d' "$((10#${BASH_REMATCH[1]}))" "$((10#${BASH_REMATCH[2]}))" "$((10#${BASH_REMATCH[3]}))"
  elif [[ "$core" =~ ^([0-9]+)\.([0-9]+)$ ]]; then
    printf '%d.%d.0' "$((10#${BASH_REMATCH[1]}))" "$((10#${BASH_REMATCH[2]}))"
  else
    printf '1.0.0'
  fi
}

xml_escape() {
  local s="$1"
  s="${s//&/&amp;}"
  s="${s//</&lt;}"
  s="${s//>/&gt;}"
  s="${s//\"/&quot;}"
  s="${s//\'/&apos;}"
  printf '%s' "$s"
}

select_sdkroot() {
  if [[ -n "${SDKROOT:-}" ]]; then
    return 0
  fi
  local clt_sdks="/Library/Developer/CommandLineTools/SDKs"
  if [[ -d "$clt_sdks/MacOSX26.5.sdk" ]]; then
    export SDKROOT="$clt_sdks/MacOSX26.5.sdk"
    echo "==> Using SDKROOT=$SDKROOT"
    return 0
  fi
  local candidate=""
  local path=""
  for path in "$clt_sdks"/MacOSX26*.sdk; do
    if [[ -d "$path" && ! -L "$path" ]]; then
      candidate="$path"
    fi
  done
  if [[ -z "$candidate" ]]; then
    for path in "$clt_sdks"/MacOSX26*.sdk; do
      if [[ -d "$path" ]]; then
        candidate="$path"
        break
      fi
    done
  fi
  if [[ -n "$candidate" ]]; then
    export SDKROOT="$candidate"
    echo "==> Using SDKROOT=$SDKROOT"
  fi
}

resolve_sign_identity() {
  if [[ -n "$SIGN_IDENTITY" ]]; then
    echo "==> Using requested signing identity: $SIGN_IDENTITY"
    return 0
  fi

  if command -v security >/dev/null 2>&1; then
    local identities=""
    identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    local matched_line=""
    matched_line="$(printf '%s\n' "$identities" | grep -E '"[^"]*ThingsReminders[^"]*"' | head -n 1 || true)"
    if [[ -z "$matched_line" ]]; then
      matched_line="$(printf '%s\n' "$identities" | grep -E '"Apple Development:' | head -n 1 || true)"
    fi
    if [[ -n "$matched_line" ]]; then
      local matched_name=""
      matched_name="$(printf '%s\n' "$matched_line" | sed -n 's/.*"\(.*\)".*/\1/p')"
      local matched_hash=""
      matched_hash="$(printf '%s\n' "$matched_line" | awk '{print $2}')"
      if [[ -n "$matched_hash" ]]; then
        SIGN_IDENTITY="$matched_hash"
        echo "==> Auto-selected signing identity: ${matched_name:-$matched_hash}"
        return 0
      fi
    fi
  fi

  SIGN_IDENTITY="-"
  echo "==> No matching code-signing identity found; falling back to ad-hoc signing (-)."
  echo "    Tip: Create a persistent self-signed Code Signing certificate (e.g. named \"ThingsReminders\")"
  echo "    in Keychain Access to prevent macOS TCC Reminders permission resets on rebuild,"
  echo "    or pass --sign-identity <id>."
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug)
      BUILD_CONFIG="debug"
      shift
      ;;
    --release)
      BUILD_CONFIG="release"
      shift
      ;;
    --sign-identity)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "ERROR: --sign-identity requires a value" >&2
        exit 1
      fi
      SIGN_IDENTITY="$2"
      shift 2
      ;;
    --bundle-id)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "ERROR: --bundle-id requires a value" >&2
        exit 1
      fi
      BUNDLE_ID="$2"
      shift 2
      ;;
    --version)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "ERROR: --version requires a value" >&2
        exit 1
      fi
      EXPLICIT_VERSION="$2"
      shift 2
      ;;
    --bump)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "ERROR: --bump requires a value (patch, minor, or major)" >&2
        exit 1
      fi
      BUMP_KIND="$2"
      BUMP_EXPLICIT=1
      shift 2
      ;;
    --no-bump)
      NO_BUMP=1
      shift
      ;;
    --skip-icon)
      SKIP_ICON=1
      shift
      ;;
    --install)
      INSTALL_APP=1
      shift
      ;;
    --test)
      RUN_TESTS=1
      shift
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

cd "$ROOT_DIR"

if [[ "$BUMP_EXPLICIT" -eq 1 && "$NO_BUMP" -eq 1 ]]; then
  echo "ERROR: --bump cannot be combined with --no-bump" >&2
  exit 1
fi
if [[ "$BUMP_EXPLICIT" -eq 1 && -n "$EXPLICIT_VERSION" ]]; then
  echo "ERROR: --bump cannot be combined with --version" >&2
  exit 1
fi
case "$BUMP_KIND" in
  patch|minor|major) ;;
  *)
    echo "ERROR: Invalid --bump value '$BUMP_KIND' (expected: patch, minor, or major)" >&2
    exit 1
    ;;
esac

PREVIOUS_VERSION="$(read_current_version)"
SHOULD_WRITE_VERSION=0
if [[ -n "$EXPLICIT_VERSION" ]]; then
  CLEAN_VERSION="${EXPLICIT_VERSION#v}"
  CLEAN_VERSION="${CLEAN_VERSION#V}"
  if [[ ! "$CLEAN_VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "ERROR: Invalid --version value '$EXPLICIT_VERSION'" >&2
    exit 1
  fi
  APP_VERSION="$CLEAN_VERSION"
  SHOULD_WRITE_VERSION=$((1 - NO_BUMP))
elif [[ "$NO_BUMP" -eq 1 ]]; then
  APP_VERSION="$PREVIOUS_VERSION"
  SHOULD_WRITE_VERSION=0
else
  APP_VERSION="$(bump_semver "$PREVIOUS_VERSION" "$BUMP_KIND")"
  SHOULD_WRITE_VERSION=1
fi
BUNDLE_VERSION="$(extract_bundle_version "$APP_VERSION")"

if [[ "$APP_VERSION" == "$PREVIOUS_VERSION" ]]; then
  echo "==> Version: $APP_VERSION (unchanged)"
else
  echo "==> Version: $PREVIOUS_VERSION -> $APP_VERSION"
fi

# Prefer MacOSX26.5.sdk when CommandLineTools lacks SwiftUIMacros for macOS 27's @State macro.
select_sdkroot

if [[ "$RUN_TESTS" -eq 1 ]]; then
  echo "==> Running tests via scripts/test.sh..."
  "$ROOT_DIR/scripts/test.sh"
fi

echo "==> Building $BUILD_CONFIG binary..."
swift build -c "$BUILD_CONFIG"

BIN_PATH="$(swift build -c "$BUILD_CONFIG" --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "ERROR: Built binary not found at $BIN_PATH" >&2
  exit 1
fi

PRESERVED_ICON=""
if [[ "$SKIP_ICON" -eq 1 && -f "$RESOURCES_DIR/AppIcon.icns" ]]; then
  PRESERVED_ICON="$(mktemp "${TMPDIR:-/tmp}/thingsreminders-icon.XXXXXX")"
  trap 'rm -f "$PRESERVED_ICON"' EXIT
  cp "$RESOURCES_DIR/AppIcon.icns" "$PRESERVED_ICON"
fi

echo "==> Preparing app bundle at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE" "$ICONSET_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

if [[ "$SKIP_ICON" -eq 1 ]]; then
  if [[ -n "$PRESERVED_ICON" && -f "$PRESERVED_ICON" ]]; then
    echo "==> Skipping icon generation; preserving existing AppIcon.icns."
    cp "$PRESERVED_ICON" "$RESOURCES_DIR/AppIcon.icns"
  else
    echo "==> Skipping icon generation (no existing AppIcon.icns found)."
  fi
else
  mkdir -p "$ICONSET_DIR"
  echo "==> Generating original AppIcon.icns..."
  swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import Foundation

let iconsetPath = CommandLine.arguments[1]
let sizes: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for entry in sizes {
    let s = CGFloat(entry.px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: entry.px,
        pixelsHigh: entry.px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let pad = s * 0.09
    let cardRect = NSRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let cardRadius = cardRect.width * 0.225
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: cardRadius, yRadius: cardRadius)

    // Soft outer shadow on larger sizes
    if entry.px >= 64 {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.018)
        shadow.shadowBlurRadius = s * 0.045
        shadow.set()
    }

    let bgGradient = NSGradient(
        colors: [
            NSColor(srgbRed: 0.24, green: 0.54, blue: 1.0, alpha: 1.0),
            NSColor(srgbRed: 0.36, green: 0.68, blue: 1.0, alpha: 1.0),
        ]
    )!
    bgGradient.draw(in: cardPath, angle: 90)

    // Clear shadow before drawing inner details
    NSShadow().set()

    // Crisp inner rounded square tray
    let innerSize = cardRect.width * 0.56
    let innerRect = NSRect(
        x: cardRect.midX - innerSize / 2,
        y: cardRect.midY - innerSize / 2,
        width: innerSize,
        height: innerSize
    )
    let innerPath = NSBezierPath(roundedRect: innerRect, xRadius: innerSize * 0.26, yRadius: innerSize * 0.26)
    NSColor.white.withAlphaComponent(0.18).setFill()
    innerPath.fill()
    NSColor.white.withAlphaComponent(0.88).setStroke()
    innerPath.lineWidth = max(1.0, s * 0.042)
    innerPath.stroke()

    // Checkmark stroke
    let checkPath = NSBezierPath()
    checkPath.move(to: NSPoint(x: innerRect.minX + innerSize * 0.24, y: innerRect.midY + innerSize * 0.01))
    checkPath.line(to: NSPoint(x: innerRect.minX + innerSize * 0.44, y: innerRect.minY + innerSize * 0.27))
    checkPath.line(to: NSPoint(x: innerRect.minX + innerSize * 0.78, y: innerRect.maxY - innerSize * 0.24))
    checkPath.lineCapStyle = .round
    checkPath.lineJoinStyle = .round
    checkPath.lineWidth = max(1.2, s * 0.068)
    NSColor.white.setStroke()
    checkPath.stroke()

    NSGraphicsContext.restoreGraphicsState()

    let data = rep.representation(using: .png, properties: [:])!
    let outURL = URL(fileURLWithPath: iconsetPath).appendingPathComponent(entry.name)
    try data.write(to: outURL)
}
SWIFT

  iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
  rm -rf "$ICONSET_DIR"
fi

BUNDLE_ID_XML="$(xml_escape "$BUNDLE_ID")"
APP_VERSION_XML="$(xml_escape "$APP_VERSION")"
BUNDLE_VERSION_XML="$(xml_escape "$BUNDLE_VERSION")"

echo "==> Writing Info.plist..."
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh-Hans</string>
	<key>CFBundleDisplayName</key>
	<string>ThingsReminders</string>
	<key>CFBundleExecutable</key>
	<string>ThingsReminders</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>${BUNDLE_ID_XML}</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleLocalizations</key>
	<array>
		<string>zh-Hans</string>
		<string>en</string>
	</array>
	<key>CFBundleName</key>
	<string>ThingsReminders</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${APP_VERSION_XML}</string>
	<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleURLName</key>
			<string>${BUNDLE_ID_XML}.url</string>
			<key>CFBundleURLSchemes</key>
			<array>
				<string>thingsreminders</string>
			</array>
		</dict>
	</array>
	<key>CFBundleVersion</key>
	<string>${BUNDLE_VERSION_XML}</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.productivity</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSAppleEventsUsageDescription</key>
	<string>ThingsReminders 需要通过系统自动化接口读取 Things 3 中的任务，以便将其复制到 Apple 提醒事项中。</string>
	<key>NSCalendarsFullAccessUsageDescription</key>
	<string>ThingsReminders 需要访问您的“日历”（仅在启用日历事件显示时），以便在日历视图中展示日程参考。</string>
	<key>NSCalendarsUsageDescription</key>
	<string>ThingsReminders 需要访问您的“日历”，以便在日历、今天与计划视图中展示系统日程参考。</string>
	<key>NSDocumentsFolderUsageDescription</key>
	<string>ThingsReminders 在文稿的 ThingsReminders 文件夹保存清单排列、显示偏好与快速录入快捷键。</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSHumanReadableCopyright</key>
	<string>Copyright © 2026 ThingsReminders. All rights reserved.</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
	<key>NSRemindersFullAccessUsageDescription</key>
	<string>ThingsReminders 需要访问您的“提醒事项”，以 Things 3 风格展示、编辑并实时双向同步您的待办清单。</string>
	<key>NSRemindersUsageDescription</key>
	<string>ThingsReminders 需要访问您的“提醒事项”，以 Things 3 风格展示、编辑并实时双向同步您的待办清单。</string>
</dict>
</plist>
PLIST

echo "==> Validating Info.plist..."
plutil -lint "$CONTENTS/Info.plist"

resolve_sign_identity
echo "==> Code signing with identity: $SIGN_IDENTITY..."
CODESIGN_ARGS=(--force --sign "$SIGN_IDENTITY")
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  CODESIGN_ARGS+=(--options runtime --timestamp)
fi
source "$ROOT_DIR/scripts/build-widgets.sh"
codesign "${CODESIGN_ARGS[@]}" --entitlements "$HOST_ENTITLEMENTS" "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

if [[ "$SHOULD_WRITE_VERSION" -eq 1 ]]; then
  printf '%s\n' "$APP_VERSION" > "$VERSION_FILE"
  echo "==> Updated $VERSION_FILE to $APP_VERSION"
fi

if [[ "$INSTALL_APP" -eq 1 ]]; then
  INSTALL_DEST="/Applications/$APP_NAME.app"
  echo "==> Installing to $INSTALL_DEST..."
  rm -rf "$INSTALL_DEST"
  ditto "$APP_BUNDLE" "$INSTALL_DEST"
  echo "==> Installed at: $INSTALL_DEST"
fi

echo "==> Done! App bundle created at: $APP_BUNDLE (version $APP_VERSION)"
