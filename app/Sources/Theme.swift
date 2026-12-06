import SwiftUI

/// A colour theme. "Paper" follows the system's light or dark mode; the others fix one.
/// Every view reads its colours through `Palette`, which answers from `Theme.current`; the root view
/// is rebuilt (`.id(theme)`) when the theme changes, so nothing needs to observe it.
struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    let scheme: ColorScheme?
    let paper, surface, surface2, ink, secondary, rule, accent, onAccent, ok, bad,
        highlight, shadow, gridLine, lightA, lightB: Color

    static func == (a: Theme, b: Theme) -> Bool { a.id == b.id }

    private(set) static var current = all[0]

    static func select(_ id: String) {
        let next = all.first { $0.id == id } ?? all[0]
        guard next != current || !styled else { return }
        current = next
        DispatchQueue.main.async(execute: applyStyle)
    }

    private static var styled = false

    /// Light or dark and the accent for the whole window, sheets and dialogs included. Set on the windows directly:
    /// `.preferredColorScheme(nil)` doesn't return to the system setting after a fixed scheme.
    static func applyStyle() {
        let style: UIUserInterfaceStyle = current.scheme == .dark ? .dark : current.scheme == .light ? .light : .unspecified
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach {
                $0.overrideUserInterfaceStyle = style
                $0.tintColor = UIColor(current.accent)   // alerts, menus and share sheets
            }
            styled = true
        }
    }

    static let all: [Theme] = [paper, graphite, midnight, oled, ocean, ember, forest, sand, sage, rose, lavender, slate]

    // MARK: - Themes

    private static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
    private static func dyn(_ dark: UIColor, _ light: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    private static func c(_ hex: UInt32, _ alpha: CGFloat = 1) -> Color { Color(rgb(hex, alpha)) }
    private static let white = UIColor.white, black = UIColor.black

    /// The original look: warm paper by day, graphite by night.
    static let paper = Theme(
        id: "paper", name: "Paper", scheme: nil,
        paper: dyn(rgb(0x0E0F11), rgb(0xF6F6F3)), surface: dyn(rgb(0x17181B), white),
        surface2: dyn(rgb(0x1F2024), rgb(0xF0F0ED)), ink: dyn(rgb(0xF5F5F5), rgb(0x0E0F11)),
        secondary: dyn(rgb(0xA3A3A3), rgb(0x595D63)), rule: dyn(white.withAlphaComponent(0.1), black.withAlphaComponent(0.1)),
        accent: dyn(rgb(0xF5F5F5), rgb(0x0E0F11)), onAccent: dyn(rgb(0x0E0F11), rgb(0xF6F6F3)),
        ok: dyn(rgb(0x4CC47F), rgb(0x1F8A4C)), bad: dyn(rgb(0xFF6B61), rgb(0xC2362F)),
        highlight: dyn(white.withAlphaComponent(0.14), white.withAlphaComponent(0.9)),
        shadow: dyn(black.withAlphaComponent(0.35), rgb(0x1A1F33, 0.07)),
        gridLine: dyn(white.withAlphaComponent(0.06), black.withAlphaComponent(0.06)),
        lightA: dyn(rgb(0x526B9E, 0.28), rgb(0x94A8D1, 0.32)), lightB: dyn(rgb(0x73665C, 0.16), rgb(0xDBCCB8, 0.30)))

    static let graphite = Theme(
        id: "graphite", name: "Graphite", scheme: .dark,
        paper: c(0x121315), surface: c(0x1B1C1F), surface2: c(0x26272B), ink: c(0xEDEDEA), secondary: c(0x989CA3),
        rule: Color(white.withAlphaComponent(0.09)), accent: c(0xEDEDEA), onAccent: c(0x121315),
        ok: c(0x4CC47F), bad: c(0xFF6B61), highlight: Color(white.withAlphaComponent(0.12)),
        shadow: Color(black.withAlphaComponent(0.4)), gridLine: Color(white.withAlphaComponent(0.05)),
        lightA: c(0x6B7280, 0.22), lightB: c(0x52525B, 0.18))

    static let midnight = Theme(
        id: "midnight", name: "Midnight", scheme: .dark,
        paper: c(0x0A0F1F), surface: c(0x111933), surface2: c(0x1A2444), ink: c(0xE6ECFF), secondary: c(0x8A98C2),
        rule: c(0xA9B8FF, 0.12), accent: c(0x7AA2FF), onAccent: c(0x081026),
        ok: c(0x5AD8A6), bad: c(0xFF7A85), highlight: c(0xC7D4FF, 0.14),
        shadow: Color(black.withAlphaComponent(0.45)), gridLine: c(0xA9B8FF, 0.06),
        lightA: c(0x3B5BDB, 0.32), lightB: c(0x7C3AED, 0.22))

    static let oled = Theme(
        id: "oled", name: "Black", scheme: .dark,
        paper: c(0x000000), surface: c(0x0E0E10), surface2: c(0x1A1A1D), ink: c(0xFFFFFF), secondary: c(0x8E8E93),
        rule: Color(white.withAlphaComponent(0.1)), accent: c(0xB69CFF), onAccent: c(0x0B0614),
        ok: c(0x4CD98A), bad: c(0xFF6961), highlight: Color(white.withAlphaComponent(0.1)),
        shadow: Color(black.withAlphaComponent(0.6)), gridLine: Color(white.withAlphaComponent(0.05)),
        lightA: c(0x8B5CF6, 0.16), lightB: c(0x1E3A8A, 0.14))

    static let ocean = Theme(
        id: "ocean", name: "Ocean", scheme: .dark,
        paper: c(0x06171C), surface: c(0x0C232A), surface2: c(0x123039), ink: c(0xE3F4F4), secondary: c(0x86A9AD),
        rule: c(0x9EE6E6, 0.11), accent: c(0x3FD0C9), onAccent: c(0x032024),
        ok: c(0x5AD89A), bad: c(0xFF7B72), highlight: c(0xBFF5F2, 0.12),
        shadow: Color(black.withAlphaComponent(0.45)), gridLine: c(0x9EE6E6, 0.05),
        lightA: c(0x0E8A8A, 0.30), lightB: c(0x1D4ED8, 0.16))

    static let ember = Theme(
        id: "ember", name: "Ember", scheme: .dark,
        paper: c(0x140D0A), surface: c(0x1E1510), surface2: c(0x2A1D16), ink: c(0xF6EBE3), secondary: c(0xB09A8C),
        rule: c(0xFFD2B0, 0.10), accent: c(0xFF9F5A), onAccent: c(0x241005),
        ok: c(0x6BD68F), bad: c(0xFF6B61), highlight: c(0xFFE3CC, 0.10),
        shadow: Color(black.withAlphaComponent(0.5)), gridLine: c(0xFFD2B0, 0.05),
        lightA: c(0xE8590C, 0.24), lightB: c(0x9A3412, 0.18))

    static let rose = Theme(
        id: "rose", name: "Rose", scheme: .light,
        paper: c(0xF8EEF0), surface: c(0xFFFAFB), surface2: c(0xF0E1E5), ink: c(0x2B1419), secondary: c(0x81626A),
        rule: c(0x5C2633, 0.11), accent: c(0xC2416B), onAccent: c(0xFFF5F8),
        ok: c(0x2E7D52), bad: c(0xB8322B), highlight: Color(white.withAlphaComponent(0.85)),
        shadow: c(0x5C2633, 0.08), gridLine: c(0x5C2633, 0.05),
        lightA: c(0xF4A6BD, 0.38), lightB: c(0xF9D3C0, 0.40))

    static let forest = Theme(
        id: "forest", name: "Forest", scheme: .dark,
        paper: c(0x0B140F), surface: c(0x122019), surface2: c(0x1A2C22), ink: c(0xE6F0E8), secondary: c(0x93A89A),
        rule: c(0xBFE3C8, 0.10), accent: c(0x8BD17C), onAccent: c(0x0C1E0E),
        ok: c(0x8BD17C), bad: c(0xFF7B72), highlight: c(0xD8F5D0, 0.10),
        shadow: Color(black.withAlphaComponent(0.45)), gridLine: c(0xBFE3C8, 0.045),
        lightA: c(0x2F7A3A, 0.28), lightB: c(0x7A6A1D, 0.14))

    static let slate = Theme(
        id: "slate", name: "Slate", scheme: .light,
        paper: c(0xEEF1F4), surface: c(0xFBFCFD), surface2: c(0xE0E5EB), ink: c(0x141A21), secondary: c(0x5D6875),
        rule: c(0x1F2C3A, 0.11), accent: c(0x2F6FDB), onAccent: c(0xF5F8FF),
        ok: c(0x2E7D4F), bad: c(0xB8322B), highlight: Color(white.withAlphaComponent(0.85)),
        shadow: c(0x1F2C3A, 0.08), gridLine: c(0x1F2C3A, 0.05),
        lightA: c(0x9DB8E8, 0.36), lightB: c(0xC9D6E3, 0.40))

    static let lavender = Theme(
        id: "lavender", name: "Lavender", scheme: .light,
        paper: c(0xF0EFF8), surface: c(0xFCFBFF), surface2: c(0xE4E2F2), ink: c(0x1B1830), secondary: c(0x6A6688),
        rule: c(0x2E2860, 0.11), accent: c(0x5B4FD6), onAccent: c(0xF7F6FF),
        ok: c(0x2E7D52), bad: c(0xB8322B), highlight: Color(white.withAlphaComponent(0.85)),
        shadow: c(0x2E2860, 0.08), gridLine: c(0x2E2860, 0.05),
        lightA: c(0xB4A9F5, 0.38), lightB: c(0xC9E3F7, 0.40))

    static let sand = Theme(
        id: "sand", name: "Sand", scheme: .light,
        paper: c(0xF5EFE5), surface: c(0xFFFCF6), surface2: c(0xEDE4D5), ink: c(0x2A2018), secondary: c(0x7B6B59),
        rule: c(0x5A3E22, 0.12), accent: c(0xB4532A), onAccent: c(0xFFF8F0),
        ok: c(0x2E7D4F), bad: c(0xB8322B), highlight: Color(white.withAlphaComponent(0.85)),
        shadow: c(0x5A3E22, 0.09), gridLine: c(0x5A3E22, 0.06),
        lightA: c(0xF2B48C, 0.35), lightB: c(0xE9D5A8, 0.40))

    static let sage = Theme(
        id: "sage", name: "Sage", scheme: .light,
        paper: c(0xEEF3EE), surface: c(0xFBFDFB), surface2: c(0xE0E9E1), ink: c(0x13201A), secondary: c(0x5B6D62),
        rule: c(0x1E3A2B, 0.11), accent: c(0x2F6B4F), onAccent: c(0xF3FAF6),
        ok: c(0x2F7D52), bad: c(0xB53A30), highlight: Color(white.withAlphaComponent(0.85)),
        shadow: c(0x1E3A2B, 0.08), gridLine: c(0x1E3A2B, 0.06),
        lightA: c(0x9CCFB3, 0.35), lightB: c(0xD9E8C4, 0.40))
}

/// The current theme's colours.
enum Palette {
    static var ink: Color { Theme.current.ink }
    static var paper: Color { Theme.current.paper }
    static var surface: Color { Theme.current.surface }
    static var surface2: Color { Theme.current.surface2 }
    static var secondary: Color { Theme.current.secondary }
    static var rule: Color { Theme.current.rule }
    static var accent: Color { Theme.current.accent }
    static var onAccent: Color { Theme.current.onAccent }
    /// Switches: the accent, except in the black-and-white themes, where an "on" switch in the ink
    /// colour can't be told from its white knob.
    static var toggle: Color { ["paper", "graphite"].contains(Theme.current.id) ? Theme.current.ok : Theme.current.accent }
    static var ok: Color { Theme.current.ok }
    static var bad: Color { Theme.current.bad }
    static var highlight: Color { Theme.current.highlight }
    static var shadow: Color { Theme.current.shadow }
    static var gridLine: Color { Theme.current.gridLine }
    static var lightA: Color { Theme.current.lightA }
    static var lightB: Color { Theme.current.lightB }
}

/// Lists and forms on the theme's backdrop instead of the system's grouped grey.
struct ThemedList: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollContentBackground(.hidden).background(Backdrop())
        } else {
            content
        }
    }
}

extension View {
    func themedList() -> some View { modifier(ThemedList()) }
    /// Row background for lists on the backdrop.
    func themedRow() -> some View { listRowBackground(Palette.surface.opacity(0.75)) }
}

/// One swatch per theme; tapping one applies it at once.
struct ThemePicker: View {
    @AppStorage("theme") private var themeID = Theme.paper.id
    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(Theme.all) { theme in
                Button {
                    Feedback.tap()
                    // The root view is rebuilt for the new colours; animating it crossfades the old into the new.
                    withAnimation(.easeInOut(duration: 0.35)) { themeID = theme.id }
                } label: { Swatch(theme: theme, selected: theme.id == themeID) }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(theme.name) theme")
                .accessibilityAddTraits(theme.id == themeID ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.vertical, 6)
    }
}

private struct Swatch: View {
    let theme: Theme
    let selected: Bool
    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.paper)
                RadialGradient(colors: [theme.lightA, .clear], center: .topLeading, startRadius: 0, endRadius: 70)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Capsule().fill(theme.ink).frame(width: 30, height: 5)
                    Capsule().fill(theme.secondary.opacity(0.7)).frame(width: 44, height: 4)
                    Capsule().fill(theme.accent).frame(width: 52, height: 12)
                }
                .padding(10)
            }
            .frame(height: 70)
            .environment(\.colorScheme, theme.scheme ?? .light)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Palette.accent : Palette.rule, lineWidth: selected ? 2 : 0.75))
            HStack(spacing: 4) {
                if selected { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundColor(Palette.accent) }
                Text(theme.name).font(.footnote.weight(selected ? .semibold : .regular)).foregroundColor(Palette.ink)
            }
        }
    }
}
