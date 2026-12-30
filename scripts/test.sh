#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

# Prefer MacOSX26.5.sdk when CommandLineTools lacks SwiftUIMacros for macOS 27's @State macro.
if [[ -z "${SDKROOT:-}" ]]; then
  CLT_SDKS="/Library/Developer/CommandLineTools/SDKs"
  if [[ -d "$CLT_SDKS/MacOSX26.5.sdk" ]]; then
    export SDKROOT="$CLT_SDKS/MacOSX26.5.sdk"
    echo "==> Using SDKROOT=$SDKROOT"
  else
    SDK_CANDIDATE=""
    for path in "$CLT_SDKS"/MacOSX26*.sdk; do
      if [[ -d "$path" && ! -L "$path" ]]; then
        SDK_CANDIDATE="$path"
      fi
    done
    if [[ -z "$SDK_CANDIDATE" ]]; then
      for path in "$CLT_SDKS"/MacOSX26*.sdk; do
        if [[ -d "$path" ]]; then
          SDK_CANDIDATE="$path"
          break
        fi
      done
    fi
    if [[ -n "$SDK_CANDIDATE" ]]; then
      export SDKROOT="$SDK_CANDIDATE"
      echo "==> Using SDKROOT=$SDKROOT"
    fi
  fi
fi

TESTING_PLUGIN_DIR="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
EXTRA_ARGS=()
if [[ -d "$TESTING_PLUGIN_DIR" ]]; then
  EXTRA_ARGS+=(-Xswiftc -plugin-path -Xswiftc "$TESTING_PLUGIN_DIR")
fi

exec swift test ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} "$@"
