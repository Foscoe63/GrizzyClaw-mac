import AppKit
import GrizzyClawCore
import SwiftUI

// MARK: - Hex colors

private extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(red: r, green: g, blue: b, opacity: alpha)
    }
}

/// Osaurus **Neon** preset (`CustomTheme.neonPreset`) — cyberpunk dark with magenta/cyan accents.
private enum NeonPalette {
    static let primaryBackground = Color(hex: 0x0a0a14)
    static let secondaryBackground = Color(hex: 0x12121f)
    static let sidebarBackground = Color(hex: 0x0e0e1a)
    static let sidebarSelected = Color(hex: 0x1f1f35)
    static let accent = Color(hex: 0xff00ff)
    static let accentLight = Color(hex: 0xff66ff)
    static let border = Color(hex: 0x3a3a55)
    static let primaryText = Color(hex: 0xf0f0f0)
    static let secondaryText = Color(hex: 0xb0b0b0)
    static let menuLabel = Color(hex: 0x909090)
    static let info = Color(hex: 0x00ddff)
    static let success = Color(hex: 0x00ff88)
}

/// Wraps secondary `Window` content so `preferredColorScheme` updates when `config.yaml` changes.
/// `GrizzyClawRootScene` only holds `@StateObject session`; child `Window` builders do not always
/// re-subscribe to `session.configStore` unless this wrapper holds `@ObservedObject configStore`.
public struct AppThemedWindowRoot<Content: View>: View {
    @ObservedObject public var configStore: ConfigStore
    @ViewBuilder public var content: () -> Content

    public init(configStore: ConfigStore, @ViewBuilder content: @escaping () -> Content) {
        self.configStore = configStore
        self.content = content
    }

    public var body: some View {
        content()
            .preferredColorScheme(AppearanceTheme.resolvedColorScheme(for: configStore.snapshot.theme))
    }
}

/// Maps `config.yaml` `theme` / `font_*` / `compact_mode` to SwiftUI `ColorScheme`, chrome colors, and `NSFont`.
public enum AppearanceTheme {
    // MARK: - Color scheme (main + auxiliary windows)

    /// Matches Python `apply_appearance_settings` theme IDs. `nil` = follow system (**Auto**).
    public static func resolvedColorScheme(for theme: String) -> ColorScheme? {
        switch normalize(theme) {
        case "light", "high contrast light", "solarized light":
            return .light
        case "dark", "high contrast dark", "nord", "solarized dark", "dracula", "monokai", "neon":
            return .dark
        case "auto (system)":
            return nil
        default:
            return nil
        }
    }

    /// Dark/light for UI that must combine **Auto** with the live `colorScheme` (e.g. Browser, Memory).
    public static func isEffectivelyDark(theme: String, colorScheme: ColorScheme) -> Bool {
        if let resolved = resolvedColorScheme(for: theme) {
            return resolved == .dark
        }
        return colorScheme == .dark
    }

    private static func normalize(_ theme: String) -> String {
        theme.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func isNeon(_ theme: String) -> Bool {
        normalize(theme) == "neon"
    }

    // MARK: - Accent / tint (named palettes)

    /// SwiftUI `.tint` for controls (sidebar selection, links, toggles). `nil` = system accent.
    public static func tintColor(theme: String) -> Color? {
        switch normalize(theme) {
        case "neon":
            return NeonPalette.accent
        case "nord":
            return Color(hex: 0x88c0d0)
        case "dracula":
            return Color(hex: 0xbd93f9)
        case "monokai":
            return Color(hex: 0xa6e22e)
        case "solarized dark":
            return Color(hex: 0x268bd2)
        default:
            return nil
        }
    }

    public static func accentColor(theme: String) -> Color {
        tintColor(theme: theme) ?? Color.accentColor
    }

    public static func sidebarSelectedBackground(theme: String) -> Color? {
        switch normalize(theme) {
        case "neon":
            return NeonPalette.sidebarSelected
        case "nord":
            return Color(hex: 0x434c5e)
        case "dracula":
            return Color(hex: 0x44475a)
        default:
            return nil
        }
    }

    // MARK: - Chrome (chat + sidebar) for named palettes

    /// Main chat / detail background. Falls back to system `textBackgroundColor` for Light / Dark / Auto.
    public static func chatBackground(theme: String) -> Color {
        switch normalize(theme) {
        case "neon":
            return NeonPalette.primaryBackground
        case "nord":
            return Color(red: 46 / 255, green: 52 / 255, blue: 64 / 255) // Nord0 #2E3440
        case "dracula":
            return Color(red: 40 / 255, green: 42 / 255, blue: 54 / 255) // #282a36
        case "monokai":
            return Color(red: 39 / 255, green: 40 / 255, blue: 34 / 255) // #272822
        case "solarized dark":
            return Color(red: 0, green: 43 / 255, blue: 54 / 255) // base03 #002b36
        case "solarized light":
            return Color(red: 253 / 255, green: 246 / 255, blue: 227 / 255) // base3 #fdf6e3
        default:
            return Color(nsColor: .textBackgroundColor)
        }
    }

    /// Left sidebar; slightly lifted from chat for named themes.
    public static func sidebarBackground(theme: String, colorScheme: ColorScheme) -> Color {
        switch normalize(theme) {
        case "neon":
            return NeonPalette.sidebarBackground
        case "nord":
            return Color(red: 59 / 255, green: 66 / 255, blue: 82 / 255) // Nord1 #3B4252
        case "dracula":
            return Color(red: 33 / 255, green: 34 / 255, blue: 44 / 255) // #21222c
        case "monokai":
            return Color(red: 30 / 255, green: 31 / 255, blue: 28 / 255)
        case "solarized dark":
            return Color(red: 7 / 255, green: 54 / 255, blue: 66 / 255) // base02 #073642
        case "solarized light":
            return Color(red: 238 / 255, green: 232 / 255, blue: 213 / 255) // base2 #eee8d5
        default:
            return colorScheme == .dark
                ? Color(red: 0.176, green: 0.176, blue: 0.176)
                : Color(red: 0.96, green: 0.96, blue: 0.97)
        }
    }

    public static func sidebarBorder(theme: String, colorScheme: ColorScheme) -> Color {
        switch normalize(theme) {
        case "neon":
            return NeonPalette.border.opacity(0.85)
        case "nord", "dracula", "monokai", "solarized dark":
            return Color.white.opacity(0.06)
        case "solarized light":
            return Color(red: 0.85, green: 0.82, blue: 0.75)
        default:
            return colorScheme == .dark
                ? Color.white.opacity(0.08)
                : Color(red: 0.9, green: 0.9, blue: 0.92)
        }
    }

    /// Primary body text on chat chrome.
    public static func primaryText(theme: String, colorScheme: ColorScheme) -> Color {
        if isNeon(theme) { return NeonPalette.primaryText }
        return colorScheme == .dark ? Color.white.opacity(0.92) : Color(red: 0.11, green: 0.11, blue: 0.12)
    }

    /// Sidebar nav / workspace labels when not selected.
    public static func sidebarMutedText(theme: String, colorScheme: ColorScheme) -> Color {
        if isNeon(theme) { return NeonPalette.secondaryText }
        return colorScheme == .dark ? Color.white.opacity(0.85) : Color(red: 0.24, green: 0.24, blue: 0.26)
    }

    /// Small caps section labels (e.g. MENU).
    public static func sidebarSectionLabel(theme: String, colorScheme: ColorScheme) -> Color {
        if isNeon(theme) { return NeonPalette.menuLabel }
        return Color(red: 0.56, green: 0.56, blue: 0.58).opacity(colorScheme == .dark ? 0.9 : 1)
    }

    /// Horizontal rules in chat header/composer.
    public static func separator(theme: String, colorScheme: ColorScheme) -> Color {
        if isNeon(theme) { return NeonPalette.border }
        return colorScheme == .dark
            ? Color(red: 0.22, green: 0.22, blue: 0.24)
            : Color(red: 0.90, green: 0.90, blue: 0.92)
    }

    /// Bottom status bar background.
    public static func statusBarBackground(theme: String, colorScheme: ColorScheme) -> Color {
        if isNeon(theme) { return NeonPalette.secondaryBackground }
        return colorScheme == .dark
            ? Color(red: 0.12, green: 0.12, blue: 0.13)
            : Color(red: 0.96, green: 0.96, blue: 0.97)
    }

    /// Logo wordmark accent (e.g. “Claw” in the sidebar).
    public static func brandAccent(theme: String) -> Color {
        if isNeon(theme) { return NeonPalette.accentLight }
        return accentColor(theme: theme)
    }

    public static func isNeonTheme(_ theme: String) -> Bool {
        isNeon(theme)
    }

    /// Preferences window panel background.
    public static func preferencesPanelBackground(theme: String, colorScheme: ColorScheme) -> Color {
        if isNeon(theme) { return NeonPalette.primaryBackground }
        if resolvedColorScheme(for: theme) == .light {
            return Color(red: 0.95, green: 0.95, blue: 0.97)
        }
        if resolvedColorScheme(for: theme) == .dark {
            return Color(red: 0.11, green: 0.11, blue: 0.12)
        }
        return colorScheme == .dark
            ? Color(red: 0.11, green: 0.11, blue: 0.12)
            : Color(red: 0.95, green: 0.95, blue: 0.97)
    }

    public static func preferencesGroupBackground(theme: String, colorScheme: ColorScheme) -> Color {
        if isNeon(theme) { return NeonPalette.secondaryBackground }
        return colorScheme == .dark
            ? Color(red: 0.17, green: 0.17, blue: 0.19)
            : Color(red: 0.99, green: 0.99, blue: 1.0)
    }

    public static func preferencesGroupBorder(theme: String, colorScheme: ColorScheme) -> Color {
        if isNeon(theme) { return NeonPalette.border }
        return colorScheme == .dark
            ? Color(red: 0.23, green: 0.23, blue: 0.25)
            : Color(red: 0.82, green: 0.82, blue: 0.86)
    }

    public static func preferencesTabSelectedFill(theme: String) -> Color {
        if isNeon(theme) { return NeonPalette.sidebarSelected }
        if let accent = tintColor(theme: theme) {
            return accent.opacity(0.55)
        }
        return Color(red: 0.42, green: 0.28, blue: 0.68)
    }

    // MARK: - Chat message bubbles

    public static func userMessageBubbleBackground(theme: String) -> Color {
        if isNeon(theme) {
            return NeonPalette.accent.opacity(0.62)
        }
        return Color(red: 0, green: 0.48, blue: 1)
    }

    public static func assistantMessageBubbleBackground(
        theme: String,
        transcriptPanel: Bool,
        isDark: Bool
    ) -> Color {
        if isNeon(theme) {
            if transcriptPanel {
                return Color(hex: 0x0d2535)
            }
            return Color(hex: 0x1a1a2e)
        }
        if transcriptPanel {
            return isDark
                ? Color(red: 0.14, green: 0.20, blue: 0.17)
                : Color(red: 0.88, green: 0.96, blue: 0.91)
        }
        if isDark {
            return Color(red: 0.23, green: 0.23, blue: 0.24)
        }
        return Color(red: 0.91, green: 0.91, blue: 0.92)
    }

    public static func messageBubbleForeground(
        theme: String,
        isUser: Bool,
        transcriptPanel: Bool,
        isDark: Bool
    ) -> Color {
        if isUser { return .white }
        if isNeon(theme), transcriptPanel {
            return Color(hex: 0x88eeff)
        }
        if transcriptPanel {
            return isDark
                ? Color(red: 0.88, green: 0.94, blue: 0.90)
                : Color(red: 0.10, green: 0.16, blue: 0.13)
        }
        return isDark ? .white : .black
    }

    public static func messageSenderLabelColor(
        theme: String,
        transcriptPanel: Bool,
        isDark: Bool
    ) -> Color {
        if isNeon(theme) {
            return transcriptPanel ? Color(hex: 0x00ddff) : NeonPalette.accentLight
        }
        if transcriptPanel {
            return isDark
                ? Color(red: 0.55, green: 0.78, blue: 0.62)
                : Color(red: 0.12, green: 0.42, blue: 0.28)
        }
        return isDark
            ? Color(red: 0.6, green: 0.6, blue: 0.62)
            : Color(red: 0.56, green: 0.56, blue: 0.58)
    }

    public static func userMessageBubbleStroke(theme: String) -> Color? {
        isNeon(theme) ? NeonPalette.accentLight.opacity(0.85) : nil
    }

    // MARK: - Typography (config.yaml `font_family`, `font_size`)

    public static func nsFont(family: String, size: CGFloat) -> NSFont {
        let f = family.trimmingCharacters(in: .whitespacesAndNewlines)
        switch f {
        case "System Default", "SF Pro":
            return NSFont.systemFont(ofSize: size)
        case "Helvetica":
            return NSFont(name: "Helvetica", size: size) ?? NSFont.systemFont(ofSize: size)
        case "Arial":
            return NSFont(name: "Arial", size: size) ?? NSFont.systemFont(ofSize: size)
        case "Inter":
            return NSFont(name: "Inter", size: size)
                ?? NSFont(name: "Inter-Regular", size: size)
                ?? NSFont.systemFont(ofSize: size)
        default:
            return NSFont.systemFont(ofSize: size)
        }
    }

    /// Base size from config, clamped for sanity.
    public static func baseFontSize(_ snapshot: UserConfigSnapshot) -> CGFloat {
        CGFloat(min(22, max(10, snapshot.fontSize)))
    }

    /// Scale relative to configured base (`font_size` in YAML).
    public static func scaledSize(_ snapshot: UserConfigSnapshot, delta: CGFloat) -> CGFloat {
        baseFontSize(snapshot) + delta
    }

    /// SwiftUI font for labels using `font_family` + scaled size from `font_size`.
    public static func swiftUIFont(_ snapshot: UserConfigSnapshot, delta: CGFloat, weight: Font.Weight = .regular) -> Font {
        let size = scaledSize(snapshot, delta: delta)
        let fam = snapshot.fontFamily.trimmingCharacters(in: .whitespacesAndNewlines)
        switch fam {
        case "System Default", "SF Pro":
            return .system(size: size, weight: weight)
        case "Helvetica":
            return .custom("Helvetica", size: size).weight(weight)
        case "Arial":
            return .custom("Arial", size: size).weight(weight)
        case "Inter":
            return .custom("Inter", size: size).weight(weight)
        default:
            return .system(size: size, weight: weight)
        }
    }
}
