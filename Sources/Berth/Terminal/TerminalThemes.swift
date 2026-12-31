import AppKit
import SwiftTerm
import SwiftUI

enum WindowAppearanceOption: String, CaseIterable, Identifiable {
    case system = "system"
    case dark = "dark"
    case light = "light"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "跟随系统"
        case .dark: "深色工作台"
        case .light: "浅色工作台"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .dark: .dark
        case .light: .light
        }
    }
}

struct ResolvedTerminalPalette {
    let id: String
    let isDark: Bool
    let background: NSColor
    let foreground: NSColor
    let caret: NSColor
    let selection: NSColor
    let border: SwiftUI.Color
    let statusBarBackground: SwiftUI.Color
    let ansi16: [SwiftTerm.Color]
}

enum TerminalThemeOption: String, CaseIterable, Identifiable {
    case adaptive = "adaptive"
    case tokyoNight = "tokyo-night"
    case catppuccinMocha = "catppuccin-mocha"
    case nord = "nord"
    case oneDarkPro = "one-dark-pro"
    case catppuccinLatte = "catppuccin-latte"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .adaptive: "自适应（跟随外观）"
        case .tokyoNight: "Tokyo Night"
        case .catppuccinMocha: "Catppuccin Mocha"
        case .nord: "Nord 极地"
        case .oneDarkPro: "One Dark Pro"
        case .catppuccinLatte: "Catppuccin Latte（浅色）"
        }
    }

    var swatchColors: [SwiftUI.Color] {
        let p = resolve(isDarkAppearance: self != .catppuccinLatte)
        return [
            SwiftUI.Color(nsColor: p.background),
            SwiftUI.Color(red: Double(p.ansi16[4].red) / 65535.0, green: Double(p.ansi16[4].green) / 65535.0, blue: Double(p.ansi16[4].blue) / 65535.0),
            SwiftUI.Color(red: Double(p.ansi16[2].red) / 65535.0, green: Double(p.ansi16[2].green) / 65535.0, blue: Double(p.ansi16[2].blue) / 65535.0),
            SwiftUI.Color(red: Double(p.ansi16[5].red) / 65535.0, green: Double(p.ansi16[5].green) / 65535.0, blue: Double(p.ansi16[5].blue) / 65535.0),
        ]
    }

    func resolve(isDarkAppearance: Bool) -> ResolvedTerminalPalette {
        switch self {
        case .adaptive:
            return isDarkAppearance ? Self.tokyoNightPalette : Self.catppuccinLattePalette
        case .tokyoNight:
            return Self.tokyoNightPalette
        case .catppuccinMocha:
            return Self.catppuccinMochaPalette
        case .nord:
            return Self.nordPalette
        case .oneDarkPro:
            return Self.oneDarkPalette
        case .catppuccinLatte:
            return Self.catppuccinLattePalette
        }
    }

    // MARK: - 精选 16 色 ANSI 调色板

    private static let tokyoNightPalette = ResolvedTerminalPalette(
        id: "tokyo-night",
        isDark: true,
        background: NSColor(hexRGB: 0x1A1B26),
        foreground: NSColor(hexRGB: 0xC0CAF5),
        caret: NSColor(hexRGB: 0x7AA2F7),
        selection: NSColor(hexRGB: 0x33467C, alpha: 0.72),
        border: SwiftUI.Color.white.opacity(0.10),
        statusBarBackground: SwiftUI.Color(red: 0.09, green: 0.10, blue: 0.14),
        ansi16: [
            c(0x15161E), c(0xF7768E), c(0x9ECE6A), c(0xE0AF68),
            c(0x7AA2F7), c(0xBB9AF7), c(0x7DCFFF), c(0xA9B1D6),
            c(0x414868), c(0xF7768E), c(0x9ECE6A), c(0xE0AF68),
            c(0x7AA2F7), c(0xBB9AF7), c(0x7DCFFF), c(0xC0CAF5),
        ]
    )

    private static let catppuccinMochaPalette = ResolvedTerminalPalette(
        id: "catppuccin-mocha",
        isDark: true,
        background: NSColor(hexRGB: 0x1E1E2E),
        foreground: NSColor(hexRGB: 0xCDD6F4),
        caret: NSColor(hexRGB: 0xF5E0DC),
        selection: NSColor(hexRGB: 0x45475A, alpha: 0.78),
        border: SwiftUI.Color.white.opacity(0.10),
        statusBarBackground: SwiftUI.Color(red: 0.10, green: 0.10, blue: 0.16),
        ansi16: [
            c(0x45475A), c(0xF38BA8), c(0xA6E3A1), c(0xF9E2AF),
            c(0x89B4FA), c(0xF5C2E7), c(0x94E2D5), c(0xBAC2DE),
            c(0x585B70), c(0xF38BA8), c(0xA6E3A1), c(0xF9E2AF),
            c(0x89B4FA), c(0xF5C2E7), c(0x94E2D5), c(0xA6ADC8),
        ]
    )

    private static let nordPalette = ResolvedTerminalPalette(
        id: "nord",
        isDark: true,
        background: NSColor(hexRGB: 0x2E3440),
        foreground: NSColor(hexRGB: 0xD8DEE9),
        caret: NSColor(hexRGB: 0x88C0D0),
        selection: NSColor(hexRGB: 0x434C5E, alpha: 0.85),
        border: SwiftUI.Color.white.opacity(0.10),
        statusBarBackground: SwiftUI.Color(red: 0.15, green: 0.18, blue: 0.22),
        ansi16: [
            c(0x3B4252), c(0xBF616A), c(0xA3BE8C), c(0xEBCB8B),
            c(0x81A1C1), c(0xB48EAD), c(0x88C0D0), c(0xE5E9F0),
            c(0x4C566A), c(0xBF616A), c(0xA3BE8C), c(0xEBCB8B),
            c(0x81A1C1), c(0xB48EAD), c(0x8FBCBB), c(0xECEFF4),
        ]
    )

    private static let oneDarkPalette = ResolvedTerminalPalette(
        id: "one-dark-pro",
        isDark: true,
        background: NSColor(hexRGB: 0x21252B),
        foreground: NSColor(hexRGB: 0xABB2BF),
        caret: NSColor(hexRGB: 0x528BFF),
        selection: NSColor(hexRGB: 0x3E4451, alpha: 0.82),
        border: SwiftUI.Color.white.opacity(0.10),
        statusBarBackground: SwiftUI.Color(red: 0.11, green: 0.13, blue: 0.16),
        ansi16: [
            c(0x282C34), c(0xE06C75), c(0x98C379), c(0xE5C07B),
            c(0x61AFEF), c(0xC678DD), c(0x56B6C2), c(0xABB2BF),
            c(0x5C6370), c(0xE06C75), c(0x98C379), c(0xE5C07B),
            c(0x61AFEF), c(0xC678DD), c(0x56B6C2), c(0xFFFFFF),
        ]
    )

    private static let catppuccinLattePalette = ResolvedTerminalPalette(
        id: "catppuccin-latte",
        isDark: false,
        background: NSColor(hexRGB: 0xF5F7FA),
        foreground: NSColor(hexRGB: 0x383A42),
        caret: NSColor(hexRGB: 0x1E66F5),
        selection: NSColor(hexRGB: 0xACB0BE, alpha: 0.45),
        border: SwiftUI.Color.black.opacity(0.08),
        statusBarBackground: SwiftUI.Color(red: 0.92, green: 0.93, blue: 0.96),
        ansi16: [
            c(0x5C5F77), c(0xD20F39), c(0x40A02B), c(0xDF8E1D),
            c(0x1E66F5), c(0x8839EF), c(0x179299), c(0xACB0BE),
            c(0x6C6F85), c(0xD20F39), c(0x40A02B), c(0xDF8E1D),
            c(0x1E66F5), c(0x8839EF), c(0x179299), c(0x4C4F69),
        ]
    )

    private static func c(_ hex: UInt32) -> SwiftTerm.Color {
        SwiftTerm.Color(
            red8: UInt16((hex >> 16) & 0xFF),
            green8: UInt16((hex >> 8) & 0xFF),
            blue8: UInt16(hex & 0xFF)
        )
    }
}

private extension NSColor {
    convenience init(hexRGB: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            srgbRed: CGFloat((hexRGB >> 16) & 0xFF) / 255.0,
            green: CGFloat((hexRGB >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hexRGB & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}
