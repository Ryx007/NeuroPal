import NPCore
import NPReading
import NPTheme
import SwiftUI

// Pieces of the reader's own look. What is chosen gets a tint, never a block
// of accent; the one filled button on a screen is the thing to do next.
// (`selected` and `selectedInk` move to NPTheme with the design round there.)
extension NPTheme {
    /// Behind what is chosen: a tab, a filter, a colour.
    var chosen: Color {
        guard let accent = Tokens.hexToRgb(palette.accentText), let ground = Tokens.hexToRgb(palette.surfaceContainer) else { return accentText.opacity(0.16) }
        return Color(token: Tokens.rgbToHex(Tokens.mix(ground, accent, 0.16)))
    }
    /// Words on it.
    var chosenInk: Color {
        guard let accent = Tokens.hexToRgb(palette.accentText), let ground = Tokens.hexToRgb(palette.surfaceContainer) else { return accentText }
        return Color(token: Tokens.rgbToHex(Tokens.fitContrast(accent, Tokens.mix(ground, accent, 0.16))))
    }

    var sectionTitle: Font { font(.displaySemi, size: 19, relativeTo: .title3) }
    var secondLine: Font { font(.body, size: 14, relativeTo: .subheadline) }
    var small: Font { font(.body, size: 13, relativeTo: .footnote) }
    var hairline: Color { outlineVariant.opacity(0.6) }
    var corner: CGFloat { isSignal ? min(12, radiusControl) : 14 }
}

/// An icon in the bars: 48 points, quiet.
struct BarButtonStyle: ButtonStyle {
    @Environment(\.npTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var chosen = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.corner, style: .continuous)
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(chosen ? theme.chosenInk : theme.onSurface)
            .frame(width: 48, height: 48)
            .background { if chosen || configuration.isPressed { shape.fill(chosen ? theme.chosen : theme.onSurface.opacity(0.08)).padding(3) } }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.35)
            .hoverEffect(.highlight)
    }
}

/// A row or a word that can be chosen: tint, not accent.
struct ChoiceStyle: ButtonStyle {
    @Environment(\.npTheme) private var theme
    var chosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.corner, style: .continuous)
        configuration.label
            .font(theme.font(chosen ? .bodySemi : .body, size: 15, relativeTo: .body))
            .foregroundStyle(chosen ? theme.chosenInk : theme.onSurface)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .background { shape.fill(chosen ? theme.chosen : configuration.isPressed ? theme.onSurface.opacity(0.06) : theme.surfaceHigh.opacity(0.5)) }
            .contentShape(shape)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .hoverEffect(.highlight)
    }
}

/// Several words in a row, one of them chosen. Wraps when they don't fit.
struct Choices<Value: Hashable>: View {
    @Environment(\.npTheme) private var theme
    let title: String
    let options: [(value: Value, label: String)]
    @Binding var value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(theme.secondLine)
                .foregroundStyle(theme.onSurfaceVariant)
                .accessibilityHidden(true)
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(options, id: \.value) { o in
                    Button(o.label) { value = o.value }
                        .buttonStyle(ChoiceStyle(chosen: o.value == value))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// Text as a button inside a sheet or a row.
struct WordButtonStyle: ButtonStyle {
    @Environment(\.npTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(theme.font(.bodySemi, size: 16, relativeTo: .body))
            .foregroundStyle(theme.accentText)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
            .hoverEffect(.highlight)
    }
}

/// The head of a sheet or a side panel: a title and Close, always in the same place.
struct PanelHead: View {
    @Environment(\.npTheme) private var theme
    let title: String
    var close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(theme.sectionTitle)
                .foregroundStyle(theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button(action: close) { Label("Close", systemImage: "xmark") }
                .buttonStyle(BarButtonStyle())
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.top, 10)
    }
}

/// What a list says when it is empty: what to do.
struct EmptyNote: View {
    @Environment(\.npTheme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(theme.bodyFont)
            .foregroundStyle(theme.onSurfaceVariant)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.vertical, 40)
    }
}

extension HighlightColour {
    /// The fill on a light or a dark ground, and the stronger ink of its underline.
    func fill(dark: Bool) -> Color { Color(token: dark ? self.dark : light) }
    func ink(dark: Bool) -> Color { Color(token: dark ? inkDark : ink) }
}

/// The mark of a highlight colour: never colour alone, its underline too.
struct ColourMark: View {
    let color: HighlightColour
    let dark: Bool
    var size: CGFloat = 28
    var chosen = false

    var body: some View {
        let ink = color.ink(dark: dark)
        ZStack(alignment: .bottom) {
            Circle().fill(color.fill(dark: dark)).overlay(Circle().strokeBorder(ink, lineWidth: chosen ? 2.5 : 1))
            Path { p in
                p.move(to: CGPoint(x: size * 0.28, y: 0))
                p.addLine(to: CGPoint(x: size * 0.72, y: 0))
                if color.underline == .double {
                    p.move(to: CGPoint(x: size * 0.28, y: 3.5))
                    p.addLine(to: CGPoint(x: size * 0.72, y: 3.5))
                }
            }
            .stroke(ink, style: StrokeStyle(lineWidth: 2, lineCap: color.underline == .dotted ? .round : .butt,
                                            dash: color.underline == .dotted ? [0.1, 4] : color.underline == .dashed ? [4, 3] : []))
            .frame(width: size, height: 5)
            .padding(.bottom, size * 0.2)
            if chosen {
                Image(systemName: "checkmark").font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(ink).frame(width: size, height: size * 0.86)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
