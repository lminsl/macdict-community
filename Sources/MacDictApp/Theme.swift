import AppKit
import SwiftUI

/// Colors and type from the mockups (design/Main.dc.html): paper, ink, one accent, calm greys.
enum Theme {
    static let paper = Color(hex: 0xFBFAF7)
    static let ink = Color(hex: 0x1B1B1A)
    static let accent = Color(hex: 0x2F4A8A)
    static let muted = Color(hex: 0x6B6860)
    static let body2 = Color(hex: 0x3B3A36)
    static let body3 = Color(hex: 0x4A4842)
    static let faint = Color(hex: 0x9A978F)
    static let hairline = Color(hex: 0xE7E4DC)
    static let hairlineSoft = Color(hex: 0xEFECE5)
    static let fieldBorder = Color(hex: 0xDCD8CE)
    static let selectedRow = Color(hex: 0xEEF1F8)
    static let bannerText = Color(hex: 0x2B3A5E)
    static let segmentTrack = Color(hex: 0xF4F2EC)
    static let panelBox = Color(hex: 0xF8F7F3)
    static let chipBorder = Color(hex: 0xE2DED5)
    static let barBackground = Color(hex: 0x1B1B1A)
    static let barActive = Color(hex: 0x3A3936)
    static let barMuted = Color(hex: 0xB9B6AE)
    static let barDivider = Color(hex: 0x4A4842)
    static let white = Color.white
    /// Calm green for "in Anki" (a win, never a warning).
    static let success = Color(hex: 0x2F6B45)
    static let successBG = Color(hex: 0xE8F2EA)
    static let chipBG = Color(hex: 0xF1EFE9)
    /// Self-test "Got it" (design/Practice: #2F7A4F). A Not yet is never red: it stays neutral.
    static let gotIt = Color(hex: 0x2F7A4F)
    static let revealBox = Color(hex: 0xF7F5F0)
    /// Amber for "something on this Mac is switched off" (design/edge/Offline). Never red.
    static let caution = Color(hex: 0x8A5A12)

    static let paperNS = NSColor(hex: 0xFBFAF7)

    /// UI sans (Inter in the mockup → the system font).
    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// Reading serif (Source Serif 4 in the mockup → New York; Noto Serif KR → AppleMyungjo).
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular, for text: String = "") -> Font {
        if TextHelpers.containsHangul(text) {
            return .custom(weight == .regular ? "AppleMyungjo" : "AppleMyungjo", size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .serif)
    }

    /// Words in the rail/trail: Korean gets the Korean serif like the mockup.
    static func word(_ size: CGFloat, _ weight: Font.Weight = .regular, for text: String) -> Font {
        TextHelpers.containsHangul(text) ? serif(size, weight, for: text) : sans(size, weight)
    }

    /// Uppercase section caption ("KOREAN–ENGLISH").
    static let caption = Font.system(size: 11, weight: .semibold)
}

enum TextHelpers {
    static func containsHangul(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) || (0x3130...0x318F).contains($0.value) }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// Uppercase caption with tracking, as in the mockup's section labels.
struct SectionCaption: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(Theme.caption)
            .tracking(0.6)
            .foregroundStyle(Theme.muted)
    }
}

extension Theme {
    /// Mixed-script label: Hangul runs in the Korean serif, everything else in the UI sans,
    /// so "bear¹ · 낳다" or "Your page · 하자" don't render wholly in one face.
    static func mixed(_ s: String, _ size: CGFloat, _ weight: Font.Weight = .regular) -> Text {
        var runs: [(String, Bool)] = []
        for ch in s {
            let isKo = TextHelpers.containsHangul(String(ch))
            let joinsKo = ch == " " && (runs.last?.1 ?? false)
            let k = isKo || joinsKo
            if let last = runs.last, last.1 == k { runs[runs.count - 1].0.append(ch) } else { runs.append((String(ch), k)) }
        }
        return runs.reduce(Text("")) { acc, run in
            acc + Text(run.0).font(run.1 ? serif(size, weight, for: run.0) : sans(size, weight))
        }
    }
}
