import UIKit

/// The colour and the small copies the app makes from a cover.
enum CoverColors {
    /// The cover's average colour.
    static func accent(from image: UIImage?) -> WidgetRGB? {
        guard let cg = image?.cgImage else { return nil }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8,
            bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var r = 0.0, g = 0.0, b = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            r += Double(pixels[i]) / 255
            g += Double(pixels[i + 1]) / 255
            b += Double(pixels[i + 2]) / 255
        }
        let count = Double(side * side)
        return WidgetRGB(r: r / count, g: g / count, b: b / count)
    }

    /// A colour of its own for a song without a cover.
    static func fallback(for seed: String) -> WidgetRGB {
        let hash = seed.utf8.reduce(5381) { (($0 << 5) &+ $0) &+ Int($1) }
        let hue = Double(hash.magnitude % 360) / 360.0
        var r: CGFloat = 0.2, g: CGFloat = 0.2, b: CGFloat = 0.3, a: CGFloat = 1
        UIColor(hue: hue, saturation: 0.55, brightness: 0.65, alpha: 1).getRed(&r, green: &g, blue: &b, alpha: &a)
        return WidgetRGB(r: r, g: g, b: b)
    }

    /// `side` in real pixels, whatever the screen's scale: widgets and the Dynamic Island drop
    /// pictures that are too big.
    static func jpeg(_ image: UIImage, side: CGFloat) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: side, height: side)
        return UIGraphicsImageRenderer(size: size, format: format)
            .image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.8)
    }
}
