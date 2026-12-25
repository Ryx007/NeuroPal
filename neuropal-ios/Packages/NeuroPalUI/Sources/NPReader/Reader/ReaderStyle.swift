import NPCore
import NPReading
import NPTheme
import SwiftUI

// Pieces the reader and the library share, beside NPTheme's own. What is
// chosen gets a tint, never a block of accent; the one filled button on a
// screen is the thing to do next.

/// An icon in the bars: 48 points, quiet.
struct BarButtonStyle: ButtonStyle {
    @Environment(\.npTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var chosen = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = theme.controlShape
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(chosen ? theme.selectedInk : theme.onSurface)
            .frame(width: 48, height: 48)
            .background { if chosen || configuration.isPressed { shape.fill(chosen ? theme.selected : theme.onSurface.opacity(0.08)).padding(3) } }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.35)
            .hoverEffect(.highlight)
    }
}

/// Looks like an `NPChip`, for what isn't a plain word: a menu, a font's name in that font.
struct ChoiceStyle: ButtonStyle {
    @Environment(\.npTheme) private var theme
    var chosen = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(theme.radiusControl, 24), style: .continuous)
        configuration.label
            .font(theme.font(.bodyMedium, size: 15, relativeTo: .callout))
            .foregroundStyle(chosen ? theme.selectedInk : theme.onSurface)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minWidth: 48, minHeight: 48)
            .background(shape.fill(chosen ? theme.selected : configuration.isPressed ? theme.surfaceHigh : Color.clear))
            .overlay(shape.strokeBorder(chosen ? theme.selectedLine : theme.outline.opacity(0.6), lineWidth: 1))
            .contentShape(shape)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .hoverEffect(.highlight)
    }
}

extension View {
    /// At most so many lines; with large text all of them, so that nothing is cut.
    func lines(_ most: Int) -> some View { modifier(Lines(most: most)) }
}

private struct Lines: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    let most: Int
    func body(content: Content) -> some View { content.lineLimit(size > .xLarge ? nil : most) }
}

extension NPChoiceRow {
    /// For something that is kept: changing the choice changes it.
    init(_ title: String, options: [(value: Value, label: String)], value: Binding<Value>) {
        self.init(title, options: options, selection: value.wrappedValue) { value.wrappedValue = $0 }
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
                .padding(.vertical, 6)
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
