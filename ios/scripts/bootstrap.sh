#!/usr/bin/env bash
#
# One-time setup for a Mac that builds the iOS app (docs/ios-plan.md §4.3):
# checks the tools, generates Secrets.swift, creates the Xcode project, creates
# the iPhone 16e simulator when it is missing, and builds once.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DEVICE_NAME="iPhone 16e"
DEVICE_TYPE="com.apple.CoreSimulator.SimDeviceType.iPhone-16e"

command -v xcodegen >/dev/null || {
    printf 'error: xcodegen is missing — brew install xcodegen\n' >&2
    exit 1
}
command -v xcodebuild >/dev/null || {
    printf 'error: xcodebuild is missing — install Xcode\n' >&2
    exit 1
}

"$SCRIPT_DIR/generate-secrets.sh"

( cd "$IOS_DIR" && xcodegen generate )

if ! xcrun simctl list devices available | grep -q "${DEVICE_NAME} ("; then
    runtime="$(xcrun simctl list runtimes \
        | grep -o 'com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]*' \
        | head -n 1)"
    [[ -n "$runtime" ]] || {
        printf 'error: no iOS simulator runtime installed\n' >&2
        exit 1
    }
    xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$runtime"
fi

xcodebuild \
    -project "$IOS_DIR/Mosaic.xcodeproj" \
    -scheme Mosaic \
    -destination "platform=iOS Simulator,name=$DEVICE_NAME" \
    build
