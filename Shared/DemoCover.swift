import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum DemoCover {
    /// Cover for the demo song: a flat sunset drawn in code, so the demo still needs
    /// no asset, network or licence. PNG data, made once.
    static let png: Data? = {
        let n = 600
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func rgb(_ hex: UInt32) -> CGColor {
            CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        let size = CGFloat(n)
        ctx.setFillColor(rgb(0x2B2147)); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        // sky bands, flat
        for (i, color) in [0x3A2A5E, 0x55306B, 0x7A3A6E].enumerated() {
            ctx.setFillColor(rgb(UInt32(color)))
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size * (0.62 - CGFloat(i) * 0.12)))
        }
        // sun
        ctx.setFillColor(rgb(0xFFA36C))
        ctx.fillEllipse(in: CGRect(x: size * 0.30, y: size * 0.30, width: size * 0.40, height: size * 0.40))
        // hills, back to front
        for (color, h, phase) in [(0x4A2C5E, 0.40, 0.0), (0x2E1E45, 0.30, 1.7), (0x1B1430, 0.20, 3.1)] {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: 0))
            for x in stride(from: 0.0, through: size, by: 4) {
                path.addLine(to: CGPoint(x: x, y: size * (h + 0.05 * sin(x / size * 5 + phase))))
            }
            path.addLine(to: CGPoint(x: size, y: 0)); path.closeSubpath()
            ctx.setFillColor(rgb(UInt32(color))); ctx.addPath(path); ctx.fillPath()
        }
        guard let image = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }()
}
