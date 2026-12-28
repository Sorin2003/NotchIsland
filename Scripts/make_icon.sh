#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ICON_DIR="${PROJECT_DIR}/Resources/Icon"
SOURCE_PNG="${ICON_DIR}/AppIcon-source.png"
MASKED_PNG="${ICON_DIR}/AppIcon.png"
ICNS_OUT="${PROJECT_DIR}/Resources/AppIcon.icns"

mkdir -p "${ICON_DIR}"

if [[ ! -f "${SOURCE_PNG}" ]]; then
    echo "Error: missing source icon at ${SOURCE_PNG}" >&2
    exit 1
fi

echo "Masking icon to macOS squircle grid..."
swift - "${SOURCE_PNG}" "${MASKED_PNG}" <<'SWIFT'
import AppKit
import Foundation

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift - <source.png> <output.png>\n", stderr)
    exit(1)
}

let sourceURL = URL(fileURLWithPath: args[1])
let outputURL = URL(fileURLWithPath: args[2])

guard let sourceImage = NSImage(contentsOf: sourceURL) else {
    fputs("Failed to load source image: \(args[1])\n", stderr)
    exit(1)
}

let canvasSize = 1024
let bodyRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let cornerRadius: CGFloat = 185

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvasSize,
    pixelsHigh: canvasSize,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to allocate bitmap rep\n", stderr)
    exit(1)
}

rep.size = NSSize(width: canvasSize, height: canvasSize)

guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Failed to create graphics context\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ctx
ctx.imageInterpolation = .high

// Clear transparent canvas
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize).fill()

let squircle = NSBezierPath(roundedRect: bodyRect, xRadius: cornerRadius, yRadius: cornerRadius)

// Soft macOS icon drop shadow
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.set()
NSColor.black.setFill()
squircle.fill()
NSGraphicsContext.restoreGraphicsState()

// Clip to squircle and draw source aspect-fill into bodyRect
NSGraphicsContext.saveGraphicsState()
squircle.addClip()

let srcSize = sourceImage.size
let srcAspect = srcSize.width / max(srcSize.height, 1)
let dstAspect = bodyRect.width / bodyRect.height
var drawRect = bodyRect
if srcAspect > dstAspect {
    let newWidth = bodyRect.height * srcAspect
    drawRect.origin.x -= (newWidth - bodyRect.width) / 2
    drawRect.size.width = newWidth
} else {
    let newHeight = bodyRect.width / srcAspect
    drawRect.origin.y -= (newHeight - bodyRect.height) / 2
    drawRect.size.height = newHeight
}

sourceImage.draw(
    in: drawRect,
    from: NSRect(origin: .zero, size: srcSize),
    operation: .sourceOver,
    fraction: 1.0
)
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

try pngData.write(to: outputURL)
SWIFT

echo "Generating iconset and AppIcon.icns..."
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TEMP_DIR}"' EXIT
ICONSET="${TEMP_DIR}/AppIcon.iconset"
mkdir -p "${ICONSET}"

for s in 16 32 128 256 512; do
    s2=$((s * 2))
    sips -z "${s}" "${s}" "${MASKED_PNG}" --out "${ICONSET}/icon_${s}x${s}.png" >/dev/null
    sips -z "${s2}" "${s2}" "${MASKED_PNG}" --out "${ICONSET}/icon_${s}x${s}@2x.png" >/dev/null
done

iconutil -c icns "${ICONSET}" -o "${ICNS_OUT}"
rm -rf "${TEMP_DIR}"
trap - EXIT

echo "Created icon:"
echo "  PNG:  ${MASKED_PNG}"
echo "  ICNS: ${ICNS_OUT}"
