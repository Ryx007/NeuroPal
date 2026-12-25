import NPTheme
import SwiftUI

/// A page of Settings: its sections under each other, nothing boxed.
struct SettingsScroll<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) { content }
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(NPBackground())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { NPBarTitle(title) }
    }
}

/// A sentence about what stands above it.
struct Note: View {
    @Environment(\.npTheme) private var theme
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
    }
}

/// A switch with its name, and a sentence where the name doesn't say it all.
struct SettingToggle: View {
    @Environment(\.npTheme) private var theme
    let title: String
    var note: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(theme.rowTitle).foregroundStyle(theme.onSurface)
                if let note { Note(note) }
            }
        }
        .npToggleTint()
        .frame(minHeight: 48)
    }
}

/// A slider with its name and what it is set to.
struct SettingSlider: View {
    @Environment(\.npTheme) private var theme
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let words: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(theme.rowTitle).foregroundStyle(theme.onSurface)
                Spacer(minLength: 12)
                Text(words(value)).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: $value, in: range, step: step)
                .tint(theme.accentText)
                .frame(minHeight: 48)
                .accessibilityLabel(title)
                .accessibilityValue(words(value))
        }
    }
}

/// Opens another page of Settings; what is set now stands at the right.
struct PlaceLink: View {
    @Environment(\.npTheme) private var theme
    let place: SettingsPlace
    var title: String?
    var value: String?

    var body: some View {
        NavigationLink(value: place) {
            HStack(spacing: 8) {
                Text(title ?? place.title).font(theme.rowTitle).foregroundStyle(theme.onSurface)
                Spacer(minLength: 12)
                if let value { Text(value).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).multilineTextAlignment(.trailing) }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.outline)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
        }
        .buttonStyle(.npRow)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
