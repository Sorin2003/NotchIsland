import AppKit
import SwiftUI

enum ArtworkColorExtractor {
    static func extractAccent(from image: NSImage?) -> Color {
        guard let image, let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .white
        }

        let size = 16
        let bytesPerPixel = 4
        let bytesPerRow = size * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: size * size * bytesPerPixel)

        guard let context = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .white
        }

        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var bestScore: CGFloat = 0
        var bestHue: CGFloat = 0
        var bestSat: CGFloat = 0
        var bestBright: CGFloat = 0

        for i in stride(from: 0, to: pixels.count, by: bytesPerPixel) {
            let r = CGFloat(pixels[i]) / 255.0
            let g = CGFloat(pixels[i + 1]) / 255.0
            let b = CGFloat(pixels[i + 2]) / 255.0
            let a = CGFloat(pixels[i + 3]) / 255.0
            if a < 0.5 { continue }

            let nsColor = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
            var h: CGFloat = 0
            var s: CGFloat = 0
            var v: CGFloat = 0
            var alpha: CGFloat = 0
            nsColor.getHue(&h, saturation: &s, brightness: &v, alpha: &alpha)

            // Ignore near-gray and very dark pixels.
            if s < 0.18 || v < 0.2 { continue }

            let score = s * v
            if score > bestScore {
                bestScore = score
                bestHue = h
                bestSat = s
                bestBright = v
            }
        }

        guard bestScore > 0 else {
            return .white
        }

        // Lift brightness so the accent stays crisp and legible on the pure black notch.
        let adjustedBrightness = max(bestBright, 0.72)
        let adjustedSaturation = min(max(bestSat, 0.42), 0.90)
        return Color(
            nsColor: NSColor(
                calibratedHue: bestHue,
                saturation: adjustedSaturation,
                brightness: adjustedBrightness,
                alpha: 1.0
            )
        )
    }
}
