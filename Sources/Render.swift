// Text to a 1-bit pixel strip, sized for a 128x32 OLED.
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A 1-bit image: `height` rows of `width` pixels, row 0 at the top.
struct Strip {
    let width: Int
    let height: Int
    var px: [Bool]

    subscript(x: Int, y: Int) -> Bool { px[y * width + x] }
}

enum Render {
    /// Draws `text` on one line, `height` pixels tall, with anti-aliasing off so every pixel is
    /// fully on or off. Hiragino Sans covers Latin, kana and kanji.
    static func strip(_ text: String, height: Int, fontName: String = "HiraginoSans-W6", size: CGFloat? = nil) -> Strip {
        let font = CTFontCreateWithName(fontName as CFString, size ?? CGFloat(height) * 0.8, nil)
        let attr = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ])
        let line = CTLineCreateWithAttributedString(attr)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let w = max(1, Int(ceil(CTLineGetTypographicBounds(line, &ascent, &descent, nil))))
        let ctx = CGContext(data: nil, width: w, height: height, bitsPerComponent: 8, bytesPerRow: w,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setShouldAntialias(false)
        ctx.setAllowsFontSmoothing(false)
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: height))
        ctx.setFillColor(gray: 1, alpha: 1)
        // Centre the glyphs' ascent + descent vertically (CoreGraphics' y runs upward).
        let baseline = (CGFloat(height) - (ascent + descent)) / 2 + descent
        ctx.textPosition = CGPoint(x: 0, y: baseline.rounded())
        CTLineDraw(line, ctx)
        let data = ctx.data!.bindMemory(to: UInt8.self, capacity: w * height)
        var px = [Bool](repeating: false, count: w * height)
        for y in 0..<height {
            for x in 0..<w { px[y * w + x] = data[y * w + x] > 127 }
        }
        return Strip(width: w, height: height, px: px)
    }

    /// Saves a strip as a PNG, each pixel drawn as a `scale`-sized OLED dot (for checking by eye).
    static func savePNG(_ s: Strip, to path: String, scale: Int = 6) {
        let W = s.width * scale + 8, H = s.height * scale + 8
        let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        for y in 0..<s.height {
            for x in 0..<s.width {
                let on = s[x, y]
                ctx.setFillColor(red: on ? 0.86 : 0.09, green: on ? 0.92 : 0.10, blue: on ? 1 : 0.13, alpha: 1)
                ctx.fill(CGRect(x: 4 + x * scale, y: H - 4 - (y + 1) * scale, width: scale - 1, height: scale - 1))
            }
        }
        let url = URL(fileURLWithPath: path) as CFURL
        let dest = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
    }
}
