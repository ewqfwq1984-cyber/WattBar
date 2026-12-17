#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/WattBar.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"

rm -rf "$BUILD_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$ICONSET_DIR"

echo "Compiling WattBar (Release, -O -whole-module-optimization)..."
clang \
    -O2 \
    -c \
    -target arm64-apple-macosx13.0 \
    "$ROOT_DIR/Sources/SMCBridge.c" \
    -o "$BUILD_DIR/SMCBridge.o"

swiftc \
    -O \
    -whole-module-optimization \
    -target arm64-apple-macosx13.0 \
    -import-objc-header "$ROOT_DIR/Sources/SMCBridge.h" \
    -framework AppKit \
    -framework SwiftUI \
    -framework Combine \
    -framework IOKit \
    "$BUILD_DIR/SMCBridge.o" \
    "$ROOT_DIR"/Sources/*.swift \
    -o "$MACOS_DIR/WattBar"

rm -f "$BUILD_DIR/SMCBridge.o"

strip -x "$MACOS_DIR/WattBar"

cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

echo "Generating AppIcon.icns..."
swift "$ROOT_DIR/Resources/make_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "Ad-hoc signing WattBar.app..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Built: $APP_BUNDLE"
du -sh "$APP_BUNDLE"
