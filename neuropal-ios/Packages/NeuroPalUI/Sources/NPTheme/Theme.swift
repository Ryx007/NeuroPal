import NPTokens
import SwiftUI

/// The resolved look a view draws with: the palette as SwiftUI colours, the
/// skin's fonts and shape. Read it with `@Environment(\.npTheme)`.
public struct NPTheme: Equatable, Sendable {
    public var palette: Palette
    public var appearance: Appearance
    /// Motion after the OS Reduce Motion setting ("Still" = no animation).
    public var motionLevel: String
    /// The OS Reduce Motion setting this theme was resolved with.
    public var reduceMotion: Bool

    public init(palette: Palette, appearance: Appearance, reduceMotion: Bool = false) {
        self.palette = palette
        self.appearance = appearance
        self.reduceMotion = reduceMotion
        self.motionLevel = Tokens.effectiveMotion(palette.motion.level, reduceMotion: reduceMotion)
    }

    /// The theme of any appearance — e.g. a proposed look in a preview.
    public init(appearance: Appearance, reduceMotion: Bool = false) {
        self.init(palette: Tokens.palette(for: appearance), appearance: appearance, reduceMotion: reduceMotion)
    }

    public static let classic = NPTheme(palette: .classicDefault, appearance: .default)
    public static let signal = NPTheme(
        palette: .signalDefault, appearance: Appearance(skin: .signal))

    public var isSignal: Bool { palette.skin == "signal" }
    public var animates: Bool { motionLevel != "Still" }
    public var colorScheme: ColorScheme { palette.dark ? .dark : .light }
    public var isLight: Bool { !palette.dark }
    /// How something answers a touch: 120 to 220 ms, ease-out; nil when nothing may move.
    public var answer: Animation? { animates ? .easeOut(duration: 0.18) : nil }
    /// Field/animation speed multiplier after Reduce Motion (0 = still).
    public var motionSpeed: Double { animates ? palette.motion.speed : 0 }

    // Colours
    public var surface: Color { Color(token: palette.surface) }
    public var surfaceLowest: Color { Color(token: palette.surfaceLowest) }
    public var surfaceLow: Color { Color(token: palette.surfaceLow) }
    public var surfaceContainer: Color { Color(token: palette.surfaceContainer) }
    public var surfaceHigh: Color { Color(token: palette.surfaceHigh) }
    public var surfaceHighest: Color { Color(token: palette.surfaceHighest) }
    public var onSurface: Color { Color(token: palette.onSurface) }
    public var onSurfaceVariant: Color { Color(token: palette.onSurfaceVariant) }
    public var outline: Color { Color(token: palette.outline) }
    public var outlineVariant: Color { Color(token: palette.outlineVariant) }
    public var primary: Color { Color(token: palette.primary) }
    public var primaryContainer: Color { Color(token: palette.primaryContainer) }
    public var onPrimary: Color { Color(token: palette.onPrimary) }
    public var secondary: Color { Color(token: palette.secondary) }
    public var tertiary: Color { Color(token: palette.tertiary) }
    public var error: Color { Color(token: palette.error) }
    public var warn: Color { Color(token: palette.warn) }
    public var accent: Color { Color(token: palette.accent) }
    public var accentFill: Color { Color(token: palette.accentFill) }
    public var accentInk: Color { Color(token: palette.accentInk) }
    public var accentDeep: Color { Color(token: palette.accentDeep) }
    /// Accent for TEXT on the surface — always ≥ 4.5:1 (contrast-fitted).
    public var accentText: Color { Color(token: palette.accentText) }
    public var line: Color { Color(token: palette.line) }
    public var control: Color { Color(token: palette.control) }
    /// Signal's hard-shadow colour (black, or ink on light bases).
    public var shadowColor: Color { Color(token: palette.shadowColor) }
    /// What is chosen (a filter, a row): a tint, with `selectedInk` on it.
    /// The full accent belongs to the one thing to do next.
    public var selected: Color { Color(token: palette.selected) }
    public var selectedInk: Color { Color(token: palette.selectedInk) }
    /// Its edge, where the tint alone would be too faint.
    public var selectedLine: Color { Color(token: palette.selectedLine) }
    /// The calming steps' own colour, never the skin's red; text on it is `calmInk`.
    public var calm: Color { Color(token: palette.calm) }
    public var calmInk: Color { Color(token: palette.calmInk) }
    /// Hairlines between rows.
    public var hairline: Color { isSignal ? line : outlineVariant.opacity(0.55) }

    // Shape
    public var radius: CGFloat { palette.shape.radius }
    public var radiusMedium: CGFloat { palette.shape.radiusMedium }
    public var radiusControl: CGFloat { palette.shape.radiusControl }
    public var border: CGFloat { palette.shape.border }
    public var shadow: CGFloat { palette.shape.shadow }

    /// A Classic-era radius in this skin (Expo `skinRadius`): Classic keeps
    /// it; Signal scales it into the corner setting (Sharp / Soft / Round).
    public func skinRadius(_ classicRadius: CGFloat) -> CGFloat {
        guard isSignal else { return classicRadius }
        guard classicRadius > 0 else { return 0 }
        return (palette.shape.radius * min(1, classicRadius / 24)).rounded()
    }
}

public extension EnvironmentValues {
    @Entry var npTheme: NPTheme = .classic
    /// Someone is overwhelmed: only the calming steps may stand out. What is
    /// loud otherwise (the accent button of the raised panel) is quiet.
    @Entry var npQuiet = false
}

public extension View {
    /// Applies a theme to a subtree: environment, colour scheme, tint. Use
    /// at a window or sheet root (it sets the PRESENTATION's colour scheme).
    func npTheme(_ theme: NPTheme) -> some View {
        environment(\.npTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .tint(theme.accentText)
    }

    /// Draws a subtree in another look without touching the window — the
    /// studio's preview card, a preset tile (Expo `ThemeOverride`).
    func npThemeOverride(_ theme: NPTheme) -> some View {
        environment(\.npTheme, theme)
            .environment(\.colorScheme, theme.colorScheme)
            .tint(theme.accentText)
    }
}
