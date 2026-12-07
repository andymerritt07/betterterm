import AppKit
import SwiftTerm
import SwiftUI

/// A complete terminal color scheme: background, text, cursor, selection and the 16 ANSI colors.
struct TerminalTheme: Identifiable, Hashable {
    let id: String
    let name: String
    let isDark: Bool
    let background: String
    let foreground: String
    let cursor: String
    let selection: String
    let accent: String
    let orange: String
    /// black, red, green, yellow, blue, magenta, cyan, white, then the bright versions.
    let ansi: [String]

    // MARK: Colors

    static func rgb(_ hex: String) -> (Double, Double, Double) {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        let v = Int(h, radix: 16) ?? 0
        return (Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255)
    }

    static func ns(_ hex: String, alpha: CGFloat = 1) -> NSColor {
        let (r, g, b) = rgb(hex)
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    static func color(_ hex: String) -> SwiftUI.Color {
        let (r, g, b) = rgb(hex)
        return SwiftUI.Color(.sRGB, red: r, green: g, blue: b)
    }

    static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        let (r1, g1, b1) = rgb(a), (r2, g2, b2) = rgb(b)
        func c(_ x: Double, _ y: Double) -> Int { Int(((x + (y - x) * t) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r1, r2), c(g1, g2), c(b1, b2))
    }

    var bg: SwiftUI.Color { Self.color(background) }
    var fg: SwiftUI.Color { Self.color(foreground) }
    var accentColor: SwiftUI.Color { Self.color(accent) }
    /// Slightly lifted background for the tab strip, sidebar and pane headers.
    var chrome: String { Self.mix(background, foreground, isDark ? 0.06 : 0.045) }
    var chromeColor: SwiftUI.Color { Self.color(chrome) }
    var chromeDeep: SwiftUI.Color { Self.color(Self.mix(background, isDark ? "#000000" : foreground, isDark ? 0.18 : 0.07)) }
    var divider: SwiftUI.Color { Self.color(Self.mix(background, foreground, 0.14)) }
    var dim: SwiftUI.Color { Self.color(Self.mix(background, foreground, 0.55)) }

    var swiftTermPalette: [SwiftTerm.Color] {
        ansi.map { hex in
            let (r, g, b) = Self.rgb(hex)
            return SwiftTerm.Color(red8: UInt16(r * 255), green8: UInt16(g * 255), blue8: UInt16(b * 255))
        }
    }

    // MARK: Highlight colors that suit this theme

    /// Named colors used by highlight rules. Dark themes use the bright ANSI colors,
    /// light themes the normal (darker) ones, so keywords stay readable on either.
    func highlight(_ name: String) -> String? {
        let base = isDark && id != "solarized-dark" ? 8 : 0
        let red = ansi[base + 1], green = ansi[base + 2], yellow = ansi[base + 3]
        let blue = ansi[base + 4], magenta = ansi[base + 5], cyan = ansi[base + 6]
        switch name {
        case "red": return red
        case "lightred": return Self.mix(red, foreground, isDark ? 0.15 : 0)
        case "orange": return orange
        case "yellow": return yellow
        case "green": return green
        case "cyan": return cyan
        case "teal": return Self.mix(cyan, green, 0.35)
        case "lightblue": return Self.mix(blue, cyan, 0.5)
        case "blue": return blue
        case "pink": return magenta
        case "purple": return Self.mix(blue, magenta, 0.55)
        case "gray": return Self.mix(background, foreground, 0.6)
        default: return nil
        }
    }

    /// The rules' stored 256-color codes map onto these names, so built-in rules follow the theme.
    static let codeToName: [String: String] = [
        "196": "red", "160": "red", "203": "lightred", "214": "orange", "208": "orange", "221": "yellow", "226": "yellow",
        "114": "green", "46": "green", "51": "cyan", "80": "teal", "117": "lightblue", "75": "blue", "33": "blue",
        "177": "pink", "141": "purple", "250": "gray", "245": "gray",
    ]

    /// Returns an SGR color parameter: truecolor from the theme where possible, else the 256-color code.
    func sgrColor(for code: String) -> String {
        if let name = Self.codeToName[code] ?? (highlight(code) != nil ? code : nil), let hex = highlight(name) {
            let (r, g, b) = Self.rgb(hex)
            return "38;2;\(Int(r * 255));\(Int(g * 255));\(Int(b * 255))"
        }
        return "38;5;\(code)"
    }

    // MARK: Catalog

    static let all: [TerminalTheme] = [
        TerminalTheme(id: "midnight", name: "Midnight", isDark: true,
                      background: "#14161B", foreground: "#D7DAE0", cursor: "#4FC1FF", selection: "#264F78",
                      accent: "#4FA3FF", orange: "#F0A35E",
                      ansi: ["#1E2127", "#E06C75", "#98C379", "#E5C07B", "#61AFEF", "#C678DD", "#56B6C2", "#ABB2BF",
                             "#5C6370", "#FF7A85", "#B5E890", "#FFD68A", "#7CC4FF", "#DE93F2", "#6FD3E0", "#FFFFFF"]),
        TerminalTheme(id: "tokyo-night", name: "Tokyo Night", isDark: true,
                      background: "#1A1B26", foreground: "#C0CAF5", cursor: "#C0CAF5", selection: "#33467C",
                      accent: "#7AA2F7", orange: "#FF9E64",
                      ansi: ["#15161E", "#F7768E", "#9ECE6A", "#E0AF68", "#7AA2F7", "#BB9AF7", "#7DCFFF", "#A9B1D6",
                             "#414868", "#F7768E", "#9ECE6A", "#E0AF68", "#7AA2F7", "#BB9AF7", "#7DCFFF", "#C0CAF5"]),
        TerminalTheme(id: "catppuccin", name: "Catppuccin Mocha", isDark: true,
                      background: "#1E1E2E", foreground: "#CDD6F4", cursor: "#F5E0DC", selection: "#45475A",
                      accent: "#CBA6F7", orange: "#FAB387",
                      ansi: ["#45475A", "#F38BA8", "#A6E3A1", "#F9E2AF", "#89B4FA", "#F5C2E7", "#94E2D5", "#BAC2DE",
                             "#585B70", "#F38BA8", "#A6E3A1", "#F9E2AF", "#89B4FA", "#F5C2E7", "#94E2D5", "#A6ADC8"]),
        TerminalTheme(id: "dracula", name: "Dracula", isDark: true,
                      background: "#282A36", foreground: "#F8F8F2", cursor: "#F8F8F2", selection: "#44475A",
                      accent: "#BD93F9", orange: "#FFB86C",
                      ansi: ["#21222C", "#FF5555", "#50FA7B", "#F1FA8C", "#BD93F9", "#FF79C6", "#8BE9FD", "#F8F8F2",
                             "#6272A4", "#FF6E6E", "#69FF94", "#FFFFA5", "#D6ACFF", "#FF92DF", "#A4FFFF", "#FFFFFF"]),
        TerminalTheme(id: "one-dark", name: "One Dark", isDark: true,
                      background: "#282C34", foreground: "#ABB2BF", cursor: "#528BFF", selection: "#3E4451",
                      accent: "#61AFEF", orange: "#D19A66",
                      ansi: ["#282C34", "#E06C75", "#98C379", "#E5C07B", "#61AFEF", "#C678DD", "#56B6C2", "#ABB2BF",
                             "#5C6370", "#E06C75", "#98C379", "#E5C07B", "#61AFEF", "#C678DD", "#56B6C2", "#FFFFFF"]),
        TerminalTheme(id: "nord", name: "Nord", isDark: true,
                      background: "#2E3440", foreground: "#D8DEE9", cursor: "#D8DEE9", selection: "#434C5E",
                      accent: "#88C0D0", orange: "#D08770",
                      ansi: ["#3B4252", "#BF616A", "#A3BE8C", "#EBCB8B", "#81A1C1", "#B48EAD", "#88C0D0", "#E5E9F0",
                             "#4C566A", "#BF616A", "#A3BE8C", "#EBCB8B", "#81A1C1", "#B48EAD", "#8FBCBB", "#ECEFF4"]),
        TerminalTheme(id: "gruvbox", name: "Gruvbox", isDark: true,
                      background: "#282828", foreground: "#EBDBB2", cursor: "#EBDBB2", selection: "#504945",
                      accent: "#FABD2F", orange: "#FE8019",
                      ansi: ["#282828", "#CC241D", "#98971A", "#D79921", "#458588", "#B16286", "#689D6A", "#A89984",
                             "#928374", "#FB4934", "#B8BB26", "#FABD2F", "#83A598", "#D3869B", "#8EC07C", "#EBDBB2"]),
        TerminalTheme(id: "solarized-dark", name: "Solarized Dark", isDark: true,
                      background: "#002B36", foreground: "#93A1A1", cursor: "#93A1A1", selection: "#0A4A5A",
                      accent: "#268BD2", orange: "#CB4B16",
                      ansi: ["#073642", "#DC322F", "#859900", "#B58900", "#268BD2", "#D33682", "#2AA198", "#EEE8D5",
                             "#002B36", "#CB4B16", "#586E75", "#657B83", "#839496", "#6C71C4", "#93A1A1", "#FDF6E3"]),
        TerminalTheme(id: "phosphor", name: "Phosphor Green", isDark: true,
                      background: "#050A05", foreground: "#3BFF6F", cursor: "#3BFF6F", selection: "#1A4D24",
                      accent: "#3BFF6F", orange: "#FFB000",
                      ansi: ["#0A140A", "#FF5F56", "#3BFF6F", "#E6E35A", "#4AA8FF", "#D17DFF", "#3FE0C5", "#B8FFC8",
                             "#2F5F38", "#FF7A70", "#7DFF9C", "#FFF27A", "#7DC2FF", "#E2A3FF", "#7DFFE6", "#E6FFEC"]),
        TerminalTheme(id: "paper", name: "Paper", isDark: false,
                      background: "#FFFFFF", foreground: "#24292F", cursor: "#0A84FF", selection: "#B4D5FE",
                      accent: "#0A84FF", orange: "#C2510B",
                      ansi: ["#24292F", "#C4213A", "#1A7F37", "#8A6100", "#0B5FD6", "#8A3FC7", "#0E7C86", "#8C959F",
                             "#57606A", "#E5534B", "#2DA44E", "#BF8700", "#218BFF", "#A475F9", "#3192AA", "#D0D7DE"]),
        TerminalTheme(id: "solarized-light", name: "Solarized Light", isDark: false,
                      background: "#FDF6E3", foreground: "#586E75", cursor: "#586E75", selection: "#EEE8D5",
                      accent: "#268BD2", orange: "#CB4B16",
                      ansi: ["#073642", "#DC322F", "#859900", "#B58900", "#268BD2", "#D33682", "#2AA198", "#EEE8D5",
                             "#002B36", "#CB4B16", "#586E75", "#657B83", "#839496", "#6C71C4", "#93A1A1", "#FDF6E3"]),
        TerminalTheme(id: "sand", name: "Sand", isDark: false,
                      background: "#F7F3EA", foreground: "#3B3A36", cursor: "#B5532B", selection: "#E3D9C3",
                      accent: "#B5532B", orange: "#B5532B",
                      ansi: ["#3B3A36", "#B83A2E", "#4E7A27", "#946C00", "#2D6CA8", "#9A4C8C", "#2B7F7A", "#A39E93",
                             "#6E6A61", "#D4513F", "#5F9632", "#B38600", "#3D86C9", "#B661A6", "#369C95", "#E8E2D4"]),
    ]

    static let fallback = all[0]

    static func named(_ id: String) -> TerminalTheme { all.first { $0.id == id } ?? fallback }
}

/// Tag colors for hosts (shown as a stripe on the tab, e.g. red for production gear).
enum TabTag: String, CaseIterable, Identifiable, Codable {
    case none, red, orange, yellow, green, teal, blue, purple, pink, gray
    var id: String { rawValue }
    var label: String { self == .none ? "None" : rawValue.capitalized }
    var color: SwiftUI.Color? {
        switch self {
        case .none: return nil
        case .red: return SwiftUI.Color(red: 0.93, green: 0.30, blue: 0.30)
        case .orange: return SwiftUI.Color(red: 0.98, green: 0.58, blue: 0.20)
        case .yellow: return SwiftUI.Color(red: 0.95, green: 0.80, blue: 0.25)
        case .green: return SwiftUI.Color(red: 0.30, green: 0.78, blue: 0.40)
        case .teal: return SwiftUI.Color(red: 0.20, green: 0.75, blue: 0.75)
        case .blue: return SwiftUI.Color(red: 0.25, green: 0.55, blue: 0.98)
        case .purple: return SwiftUI.Color(red: 0.66, green: 0.45, blue: 0.95)
        case .pink: return SwiftUI.Color(red: 0.96, green: 0.45, blue: 0.70)
        case .gray: return SwiftUI.Color(white: 0.6)
        }
    }
}

enum CursorShape: String, CaseIterable, Identifiable, Codable {
    case block = "Block", bar = "Bar", underline = "Underline"
    var id: String { rawValue }
    func style(blink: Bool) -> CursorStyle {
        switch self {
        case .block: return blink ? .blinkBlock : .steadyBlock
        case .bar: return blink ? .blinkBar : .steadyBar
        case .underline: return blink ? .blinkUnderline : .steadyUnderline
        }
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = TerminalTheme.fallback }
extension EnvironmentValues {
    var termTheme: TerminalTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// A small rendered sample of a theme, used in the theme pickers.
struct ThemePreview: View {
    let theme: TerminalTheme
    var compact = false

    private func c(_ name: String) -> SwiftUI.Color { TerminalTheme.color(theme.highlight(name) ?? theme.foreground) }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 1 : 2) {
            HStack(spacing: 4) {
                ForEach(0..<3) { i in Circle().fill([SwiftUI.Color.red, .yellow, .green][i].opacity(0.85)).frame(width: 6, height: 6) }
                Spacer()
            }
            .padding(.bottom, 2)
            Group {
                (Text("core-sw1#").foregroundColor(theme.fg) + Text(" show ip int brief").foregroundColor(theme.fg.opacity(0.8)))
                (Text("Gi1/0/1  ").foregroundColor(c("lightblue")) + Text("10.20.30.1  ").foregroundColor(c("cyan"))
                    + Text("up").foregroundColor(c("green")).bold())
                (Text("Te1/0/2  ").foregroundColor(c("lightblue")) + Text("unassigned  ").foregroundColor(theme.fg)
                    + Text("down").foregroundColor(c("red")).bold())
                if !compact {
                    (Text("%LINK-3-UPDOWN").foregroundColor(c("red")).bold() + Text(" 0011.2233.4455").foregroundColor(c("pink")))
                    HStack(spacing: 2) {
                        ForEach(0..<8) { i in Rectangle().fill(TerminalTheme.color(theme.ansi[i + 8])).frame(height: 5) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .padding(.top, 3)
                }
            }
            .font(.system(size: compact ? 8.5 : 9.5, design: .monospaced))
            .lineLimit(1)
        }
        .padding(compact ? 7 : 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(theme.bg))
    }
}
