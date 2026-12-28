#!/usr/bin/env bash
set -euo pipefail

# Draws the picture behind the disk image window: where to drag the app, and how to open it the
# first time. Run it after changing the text, then run make_installer.sh. The icon positions and the
# window size are set in dmg_layout.swift and have to match.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUT="${PROJECT_DIR}/Resources/Installer/background.tiff"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TEMP_DIR}"' EXIT

mkdir -p "$(dirname "${OUT}")"

swift - "${TEMP_DIR}" <<'SWIFT'
import AppKit

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1])
let size = NSSize(width: 660, height: 540)

let ink = NSColor(srgbRed: 0.07, green: 0.12, blue: 0.24, alpha: 1)
let secondaryInk = NSColor(srgbRed: 0.24, green: 0.30, blue: 0.43, alpha: 1)
let accent = NSColor(srgbRed: 0.09, green: 0.35, blue: 0.80, alpha: 1)

/// Rectangles are measured from the top left corner, like Finder's icon positions.
func flipped(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
    NSRect(x: x, y: size.height - y - height, width: width, height: height)
}

func drawText(
    _ parts: [(String, NSFont.Weight)], size fontSize: CGFloat, color: NSColor, in rect: NSRect,
    alignment: NSTextAlignment = .left
) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    paragraph.lineSpacing = 2.5
    let text = NSMutableAttributedString()
    for (string, weight) in parts {
        text.append(NSAttributedString(string: string, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]))
    }
    let needed = text.boundingRect(
        with: NSSize(width: rect.width, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading])
    precondition(needed.height <= rect.height, "Text does not fit: \(text.string)")
    text.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
}

func drawStep(_ number: Int, title: String, x: CGFloat, y: CGFloat, width: CGFloat) {
    let badge = flipped(x, y, 24, 24)
    accent.setFill()
    NSBezierPath(ovalIn: badge).fill()
    drawText([("\(number)", .bold)], size: 13, color: .white,
             in: flipped(x, y + 4, 24, 20), alignment: .center)
    drawText([(title, .semibold)], size: 15, color: ink, in: flipped(x + 34, y + 2, width - 34, 22))
}

func drawBackground() {
    NSGradient(
        starting: NSColor(srgbRed: 0.97, green: 0.98, blue: 1.00, alpha: 1),
        ending: NSColor(srgbRed: 0.86, green: 0.91, blue: 0.99, alpha: 1)
    )!.draw(in: NSRect(origin: .zero, size: size), angle: -90)

    drawStep(1, title: "Drag NotchIsland to Applications", x: 32, y: 24, width: 560)

    // Arrow between the two icons.
    let arrow = NSBezierPath()
    let arrowY = size.height - 140
    arrow.move(to: NSPoint(x: 288, y: arrowY))
    arrow.line(to: NSPoint(x: 370, y: arrowY))
    arrow.move(to: NSPoint(x: 354, y: arrowY + 15))
    arrow.line(to: NSPoint(x: 370, y: arrowY))
    arrow.line(to: NSPoint(x: 354, y: arrowY - 15))
    arrow.lineWidth = 5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    accent.withAlphaComponent(0.75).setStroke()
    arrow.stroke()

    for x in [CGFloat(24), 338] {
        let card = NSBezierPath(roundedRect: flipped(x, 240, 298, 144), xRadius: 14, yRadius: 14)
        NSColor.white.withAlphaComponent(0.85).setFill()
        card.fill()
        accent.withAlphaComponent(0.18).setStroke()
        card.stroke()
    }

    drawStep(2, title: "Open it once", x: 40, y: 256, width: 266)
    drawText([
        ("macOS blocks it the first time, because Apple has not checked this app.\n\nClick ", .regular),
        ("Done", .bold),
        (", not Move to Trash.", .regular),
    ], size: 13, color: secondaryInk, in: flipped(40, 292, 266, 84))

    drawStep(3, title: "Allow it", x: 354, y: 256, width: 266)
    drawText([
        ("Go to ", .regular),
        ("System Settings › Privacy & Security", .bold),
        (" and scroll down to NotchIsland.\n\nClick ", .regular),
        ("Open Anyway", .bold),
        (" and confirm.", .regular),
    ], size: 13, color: secondaryInk, in: flipped(354, 292, 266, 84))

    drawText([
        ("You do this once for each version you download.\nNotchIsland has no icon in the Dock or menu bar: point at the notch to open it.", .medium),
    ], size: 13, color: secondaryInk, in: flipped(32, 402, 596, 44), alignment: .center)
}

for scale in [1, 2] {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
        pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    drawBackground()
    NSGraphicsContext.restoreGraphicsState()
    let png = rep.representation(using: .png, properties: [:])!
    try png.write(to: outputDir.appendingPathComponent("background@\(scale)x.png"))
}
SWIFT

# One file with both resolutions, so the window is sharp on Retina displays.
tiffutil -cathidpicheck "${TEMP_DIR}/background@1x.png" "${TEMP_DIR}/background@2x.png" -out "${OUT}" 2>/dev/null
echo "Created ${OUT}"
