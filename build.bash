#!/bin/bash
# Build Mirror.app from mirror.swift
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Mirror"
APP_DIR="${APP_NAME}.app"

if ! command -v swiftc >/dev/null 2>&1; then
    echo "swiftc not found. Install Xcode Command Line Tools first:"
    echo "  xcode-select --install"
    exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

swiftc -O mirror.swift \
    -o "$APP_DIR/Contents/MacOS/${APP_NAME}" \
    -framework Cocoa -framework AVFoundation

# --- Generate Mirror.icns from the 🪞 emoji -------------------------------
ICONSET_DIR="Mirror.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

ICON_SWIFT=$(mktemp /tmp/mirror_icon_XXXXXX).swift
cat > "$ICON_SWIFT" <<'SWIFT'
import AppKit

let emoji = "🪞"
let iconsetDir = "Mirror.iconset"
let sizes: [(name: String, px: Int)] = [
    ("icon_16x16",        16),
    ("icon_16x16@2x",     32),
    ("icon_32x32",        32),
    ("icon_32x32@2x",     64),
    ("icon_128x128",     128),
    ("icon_128x128@2x",  256),
    ("icon_256x256",     256),
    ("icon_256x256@2x",  512),
    ("icon_512x512",     512),
    ("icon_512x512@2x", 1024),
]

for size in sizes {
    let px = size.px
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 32
    ) else { fatalError("alloc bitmap \(px)") }
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Transparent background.
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: px, height: px).fill()

    // Draw the emoji centered, sized to fill most of the icon.
    let font = NSFont.systemFont(ofSize: CGFloat(px) * 0.82)
    let attrs: [NSAttributedString.Key: Any] = [.font: font]
    let str = NSAttributedString(string: emoji, attributes: attrs)
    let sz = str.size()
    let drawRect = NSRect(
        x: (CGFloat(px) - sz.width)  / 2,
        y: (CGFloat(px) - sz.height) / 2,
        width: sz.width, height: sz.height
    )
    str.draw(in: drawRect)

    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        fatalError("png encode \(px)")
    }
    try data.write(to: URL(fileURLWithPath: "\(iconsetDir)/\(size.name).png"))
}
SWIFT

ICON_BIN=$(mktemp /tmp/mirror_icon_bin_XXXXXX)
swiftc "$ICON_SWIFT" -framework AppKit -o "$ICON_BIN"
"$ICON_BIN"
rm -f "$ICON_SWIFT" "$ICON_BIN"

iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/Mirror.icns"
rm -rf "$ICONSET_DIR"
# --------------------------------------------------------------------------

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Mirror</string>
    <key>CFBundleDisplayName</key>
    <string>Mirror</string>
    <key>CFBundleIdentifier</key>
    <string>local.mirror</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleExecutable</key>
    <string>Mirror</string>
    <key>CFBundleIconFile</key>
    <string>Mirror</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>11.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSCameraUsageDescription</key>
    <string>Mirror needs camera access to show your reflection.</string>
</dict>
</plist>
PLIST

# Ad-hoc sign so macOS will run it without "damaged app" errors.
codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "Built $(pwd)/$APP_DIR"
echo "Double-click it, or drag to /Applications."
