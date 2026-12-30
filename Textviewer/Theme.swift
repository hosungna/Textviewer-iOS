import SwiftUI
import UIKit

/// An sRGB color kept as components so the same palette drives SwiftUI and CoreText.
struct RGB {
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat

    init(_ hex: UInt32) {
        r = CGFloat((hex >> 16) & 0xFF) / 255
        g = CGFloat((hex >> 8) & 0xFF) / 255
        b = CGFloat(hex & 0xFF) / 255
    }

    init(r: CGFloat, g: CGFloat, b: CGFloat) {
        self.r = r
        self.g = g
        self.b = b
    }

    var color: Color { Color(red: Double(r), green: Double(g), blue: Double(b)) }
    var uiColor: UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }

    func mixed(with other: RGB, _ t: CGFloat) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }
}

/// Reader theme — the exact colors of the BookReader / Android Textviewer themes.
struct ReaderTheme {
    let id: String
    let paper: RGB
    let ink: RGB
    let muted: RGB
    let desk: RGB
    let bar: RGB
    let barText: RGB
    let accent: RGB
    let match: RGB
    let currentMatch: RGB
    let dark: Bool

    var cover: RGB { accent.mixed(with: RGB(0x000000), dark ? 0.72 : 0.45) }
    var pageEdge: RGB { paper.mixed(with: RGB(0x000000), 0.18) }
}

let READER_THEMES: [ReaderTheme] = [
    ReaderTheme(id: "Paper", paper: RGB(0xFBF8F1), ink: RGB(0x26221C), muted: RGB(0x81796B),
                desk: RGB(0x57483B), bar: RGB(0xF3EDE1), barText: RGB(0x3A332A), accent: RGB(0x9A3B2E),
                match: RGB(0xF6E3A1), currentMatch: RGB(0xF2B45C), dark: false),
    ReaderTheme(id: "Sepia", paper: RGB(0xF1E3C6), ink: RGB(0x42301C), muted: RGB(0x836C4D),
                desk: RGB(0x3F2D20), bar: RGB(0xE6D4B1), barText: RGB(0x3A332A), accent: RGB(0x8C3A1F),
                match: RGB(0xE8C976), currentMatch: RGB(0xE09D4B), dark: false),
    ReaderTheme(id: "Green", paper: RGB(0xDDE9D8), ink: RGB(0x22301F), muted: RGB(0x5F7359),
                desk: RGB(0x2F4031), bar: RGB(0xCFDFCA), barText: RGB(0x22301F), accent: RGB(0xA0412F),
                match: RGB(0xEFE08E), currentMatch: RGB(0xEDB45A), dark: false),
    ReaderTheme(id: "Night", paper: RGB(0x1F1E1C), ink: RGB(0xC9C2B4), muted: RGB(0x8A8376),
                desk: RGB(0x0F0E0D), bar: RGB(0x191816), barText: RGB(0xC9C2B4), accent: RGB(0xD07A5E),
                match: RGB(0x5A4A1E), currentMatch: RGB(0x8A5A1C), dark: true)
]

func themeFor(_ id: String) -> ReaderTheme {
    READER_THEMES.first { $0.id == id } ?? READER_THEMES[0]
}

/// Formats a line-spacing value as "1.5" / "1.55" without trailing zeros, like the Android app.
func formatSpacing(_ value: CGFloat) -> String {
    let hundredths = Int((value * 100).rounded())
    let whole = hundredths / 100
    let tenths = (hundredths % 100) / 10
    let hundredthsDigit = hundredths % 10
    return hundredthsDigit == 0 ? "\(whole).\(tenths)" : "\(whole).\(tenths)\(hundredthsDigit)"
}
