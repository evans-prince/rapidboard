import AppKit
import SwiftUI

/// A color stored as sRGB components so boards look the same on every Mac.
struct RGBA: Codable, Hashable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double
}

extension RGBA {
    init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.init(r: r, g: g, b: b, a: a)
    }

    init(hex: UInt32, alpha: Double = 1) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255,
                  g: Double((hex >> 8) & 0xFF) / 255,
                  b: Double(hex & 0xFF) / 255,
                  a: alpha)
    }

    init(nsColor: NSColor) {
        let c = nsColor.usingColorSpace(.sRGB) ?? NSColor.black
        self.init(r: Double(c.redComponent), g: Double(c.greenComponent),
                  b: Double(c.blueComponent), a: Double(c.alphaComponent))
    }

    init(color: Color) {
        self.init(nsColor: NSColor(color))
    }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
    }

    var cgColor: CGColor { nsColor.cgColor }

    var color: Color { Color(nsColor: nsColor) }

    func withAlpha(_ alpha: Double) -> RGBA {
        RGBA(r: r, g: g, b: b, a: alpha)
    }

    /// Default black ink turns light on a dark board, so text and lines stay readable.
    /// Other colors are kept as they are.
    func adapted(dark: Bool) -> RGBA {
        guard dark, abs(r - Palette.black.r) < 0.02, abs(g - Palette.black.g) < 0.02,
              abs(b - Palette.black.b) < 0.02 else { return self }
        return Palette.inkOnDark.withAlpha(a)
    }

    /// How a fill looks on a dark board. Light grays and white turn dark, other colors
    /// get deeper, so a board in Dark Mode isn't full of bright patches.
    /// Exports always use the light colors.
    func adaptedFill(dark: Bool) -> RGBA {
        guard dark else { return self }
        let ns = nsColor.usingColorSpace(.sRGB) ?? nsColor
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        ns.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let result: NSColor
        if saturation < 0.12 {
            // Neutral: flip light and dark, keeping a little contrast with the board.
            let flipped: CGFloat = max(0, min(1, 1 - brightness))
            result = NSColor(hue: hue, saturation: saturation, brightness: flipped, alpha: alpha)
        } else {
            let deeper: CGFloat = brightness * 0.6
            let richer: CGFloat = min(1, saturation * 1.12)
            result = NSColor(hue: hue, saturation: richer, brightness: deeper, alpha: alpha)
        }
        return RGBA(nsColor: result)
    }

    /// True for colors where white text reads better than black.
    var isDark: Bool {
        (0.299 * r + 0.587 * g + 0.114 * b) < 0.55
    }
}

/// Named colors used across the app.
enum Palette {
    static let black = RGBA(hex: 0x1D1D1F)
    static let white = RGBA(hex: 0xFFFFFF)
    static let canvas = RGBA(hex: 0xFBFBF9)
    static let canvasDark = RGBA(hex: 0x1E1E20)
    static let gridLine = RGBA(hex: 0xE6E6E2)
    static let gridLineDark = RGBA(hex: 0x2E2E31)
    static let dot = RGBA(hex: 0xCFCFCA)
    static let dotDark = RGBA(hex: 0x48484C)
    static let inkOnDark = RGBA(hex: 0xF2F2F4)
    static let accent = RGBA(hex: 0x4F5BD5)
    /// Freeform-style yellow for alignment guides.
    static let guide = RGBA(hex: 0xF2BE22)

    /// The twelve fill colors in the fill popover, two rows of six.
    static let fillColors: [RGBA] = [
        RGBA(hex: 0x111113), RGBA(hex: 0x4A4A4F), RGBA(hex: 0xFFFFFF),
        RGBA(hex: 0x3FA58E), RGBA(hex: 0xC2307A), RGBA(hex: 0x6A3FD8),
        RGBA(hex: 0xD9442F), RGBA(hex: 0xF29B38), RGBA(hex: 0xD4B13C),
        RGBA(hex: 0x4DA34A), RGBA(hex: 0x62B3EC), RGBA(hex: 0x2F5EDB)
    ]

    /// Colors for text and ink: the default black first.
    static let textColors: [RGBA] = [
        RGBA(hex: 0x1D1D1F), RGBA(hex: 0x6E6E73), RGBA(hex: 0xFFFFFF),
        RGBA(hex: 0x3FA58E), RGBA(hex: 0xC2307A), RGBA(hex: 0x6A3FD8),
        RGBA(hex: 0xD9442F), RGBA(hex: 0xF29B38), RGBA(hex: 0xD4B13C),
        RGBA(hex: 0x4DA34A), RGBA(hex: 0x62B3EC), RGBA(hex: 0x2F5EDB)
    ]

    /// Board colors offered in the background menu, with names of our own.
    static let boardColors: [(name: String, color: RGBA)] = [
        ("Paper", RGBA(hex: 0xF7F3EA)),
        ("Mist", RGBA(hex: 0xEEF0F3)),
        ("Ice", RGBA(hex: 0xE6EFF8)),
        ("Sage", RGBA(hex: 0xE7F0E8)),
        ("Plum", RGBA(hex: 0x4A2E3F)),
        ("Midnight", RGBA(hex: 0x1D3557)),
        ("Slate", RGBA(hex: 0x3A4045)),
        ("Ink", RGBA(hex: 0x26272B))
    ]

    /// Sticky note colors, in the order shown in the format bar.
    static let stickyColors: [RGBA] = [
        RGBA(hex: 0xFFE27A), // yellow
        RGBA(hex: 0xFFC48C), // orange
        RGBA(hex: 0xFFADC6), // pink
        RGBA(hex: 0xD9B8FF), // purple
        RGBA(hex: 0xA9D2FF), // blue
        RGBA(hex: 0xB5EBC0), // green
        RGBA(hex: 0xE3E3E3)  // gray
    ]

    /// General purpose swatches for fills, borders, text and ink.
    static let swatches: [RGBA] = [
        RGBA(hex: 0x1D1D1F), RGBA(hex: 0x6E6E73), RGBA(hex: 0xC7C7CC), RGBA(hex: 0xFFFFFF),
        RGBA(hex: 0xE5484D), RGBA(hex: 0xF5821F), RGBA(hex: 0xF7C325), RGBA(hex: 0x34A853),
        RGBA(hex: 0x14B8A6), RGBA(hex: 0x2F6BFF), RGBA(hex: 0x7C4DFF), RGBA(hex: 0xE84393),
        RGBA(hex: 0xFDE2E1), RGBA(hex: 0xFFEBD6), RGBA(hex: 0xFFF6CC), RGBA(hex: 0xDDF5E3),
        RGBA(hex: 0xD7F5F1), RGBA(hex: 0x62B3EC), RGBA(hex: 0xEADFFF), RGBA(hex: 0xFCE0EF)
    ]

    /// New shapes are solid light blue with no border.
    static let defaultShapeFill = RGBA(hex: 0x62B3EC)
    static let defaultShapeStroke = RGBA(hex: 0x2F6BFF)
    static let defaultLine = RGBA(hex: 0x1D1D1F)
    static let highlighter = RGBA(hex: 0xF7E733)
}
