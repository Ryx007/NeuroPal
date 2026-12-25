import NPTheme
import NPTokens
import SwiftUI

/// A look as a small page: its surface and heading, its panel, its button.
struct LookPreview: View {
    let appearance: Appearance

    var body: some View { Page().npThemeOverride(NPTheme(appearance: appearance, reduceMotion: true)).accessibilityHidden(true) }

    private struct Page: View {
        @Environment(\.npTheme) private var theme

        var body: some View {
            let page = RoundedRectangle(cornerRadius: 12, style: .continuous)
            let panel = RoundedRectangle(cornerRadius: theme.radius * 0.4, style: .continuous)
            let drop = theme.isSignal ? theme.shadow * 0.6 : 0
            VStack(alignment: .leading, spacing: 10) {
                // Drawn, not set: a picture of words, which nobody has to read or hear.
                Canvas { gc, size in
                    let words = Text("Good day").font(.custom(theme.fontName(.displaySemi), fixedSize: 15)).foregroundStyle(theme.onSurface)
                    gc.draw(words, at: CGPoint(x: 0, y: size.height / 2), anchor: .leading)
                }
                .frame(height: 18)
                VStack(alignment: .leading, spacing: 7) {
                    Capsule().fill(theme.onSurface).frame(width: 40, height: 4)
                    Capsule().fill(theme.onSurfaceVariant).frame(width: 54, height: 3)
                    RoundedRectangle(cornerRadius: min(7, theme.radiusControl * 0.45), style: .continuous).fill(theme.accentFill)
                        .frame(width: 38, height: 14)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(panel.fill(theme.surfaceContainer))
                .overlay(panel.strokeBorder(theme.isSignal ? theme.line : theme.outlineVariant.opacity(0.35), lineWidth: 1))
                .background(panel.fill(theme.shadowColor).offset(x: drop, y: drop))
                .padding([.trailing, .bottom], drop)
                HStack(spacing: 6) {
                    Circle().fill(theme.calm).frame(width: 9, height: 9)
                    Capsule().fill(theme.onSurfaceVariant).frame(width: 34, height: 3)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: 122, alignment: .top) // the same for every look, whatever its shadow
            .background(page.fill(theme.surface))
            .overlay(page.strokeBorder(theme.outlineVariant.opacity(0.7), lineWidth: 1))
        }
    }
}

/// A look to tap: it applies at once.
struct LookTile: View {
    @Environment(\.npTheme) private var theme
    let name: String
    let appearance: Appearance
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                LookPreview(appearance: appearance)
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.onSurface, lineWidth: 2).opacity(selected ? 1 : 0))
                HStack(spacing: 4) {
                    if selected { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
                    Text(name).font(theme.font(selected ? .bodySemi : .bodyMedium, size: 14, relativeTo: .subheadline))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(theme.onSurface)
            }
        }
        .buttonStyle(.npRow)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
