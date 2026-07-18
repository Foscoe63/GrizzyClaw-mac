import SwiftUI

/// Active `config.yaml` theme while the Preferences window is open (live preview).
public enum PreferencesChromeEnvironment {
    public struct ThemeNameKey: EnvironmentKey {
        public static let defaultValue = "Light"
    }
}

public extension EnvironmentValues {
    var preferencesThemeName: String {
        get { self[PreferencesChromeEnvironment.ThemeNameKey.self] }
        set { self[PreferencesChromeEnvironment.ThemeNameKey.self] = newValue }
    }
}

/// Full-window panel fill; uses the selected theme from Preferences (including **Neon**).
public struct PreferencesPanelChromeBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.preferencesThemeName) private var themeName

    public init() {}

    public var body: some View {
        Rectangle()
            .fill(PreferencesTheme.panelFill(theme: themeName, colorScheme: colorScheme))
            .ignoresSafeArea()
    }
}

/// Visual language for Preferences; named palettes delegate to ``AppearanceTheme``.
enum PreferencesTheme {
    static let labelColumnWidth: CGFloat = 220
    static let numericFieldWidth: CGFloat = 88
    static let horizontalInset: CGFloat = 40
    static let groupCornerRadius: CGFloat = 8

    static let panelBackgroundDark = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let panelBackgroundLight = Color(red: 0.95, green: 0.95, blue: 0.97)
    static let groupBackgroundDark = Color(red: 0.17, green: 0.17, blue: 0.19)
    static let groupBorderDark = Color(red: 0.23, green: 0.23, blue: 0.25)
    static let groupBackgroundLight = Color(red: 0.99, green: 0.99, blue: 1.0)
    static let groupBorderLight = Color(red: 0.82, green: 0.82, blue: 0.86)

    static let accentPurple = Color(red: 0.58, green: 0.42, blue: 0.95)
    static let tabSelectedFill = Color(red: 0.42, green: 0.28, blue: 0.68)

    static func panelFill(theme: String, colorScheme: ColorScheme) -> Color {
        AppearanceTheme.preferencesPanelBackground(theme: theme, colorScheme: colorScheme)
    }

    static func groupFill(theme: String, colorScheme: ColorScheme) -> Color {
        AppearanceTheme.preferencesGroupBackground(theme: theme, colorScheme: colorScheme)
    }

    static func groupStroke(theme: String, colorScheme: ColorScheme) -> Color {
        AppearanceTheme.preferencesGroupBorder(theme: theme, colorScheme: colorScheme)
    }

    static func tabSelectedFill(theme: String) -> Color {
        AppearanceTheme.preferencesTabSelectedFill(theme: theme)
    }

    static func controlTint(theme: String) -> Color {
        AppearanceTheme.tintColor(theme: theme) ?? accentPurple
    }

    /// Legacy call sites without theme context.
    static func groupFill(_ scheme: ColorScheme) -> Color {
        groupFill(theme: "Light", colorScheme: scheme)
    }

    static func groupStroke(_ scheme: ColorScheme) -> Color {
        groupStroke(theme: "Light", colorScheme: scheme)
    }
}
