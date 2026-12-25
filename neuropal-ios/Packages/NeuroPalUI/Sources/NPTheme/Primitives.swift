import NPCore
import NPTokens
import SwiftUI

// The parts every screen is made of (docs/DESIGN.md). One loud thing per
// screen: the primary button. What is chosen gets a tint. Titles are words. A
// box is a thing you can pick up, and at most one panel per screen is raised.

// MARK: - The raised panel

/// The skin's panel: Signal's border and offset shadow, Classic's soft glass.
struct NPPanelModifier: ViewModifier {
    @Environment(\.npTheme) private var theme
    @Environment(\.npQuiet) private var quiet

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
        if theme.isSignal {
            let depth = quiet ? 0 : theme.shadow
            content
                .background(shape.fill(theme.surfaceContainer))
                .overlay { shape.strokeBorder(theme.line, lineWidth: max(1, theme.border)) }
                .background { shape.fill(theme.shadowColor).offset(x: depth, y: depth) }
                .padding([.trailing, .bottom], depth) // the shadow is part of its size
        } else {
            content
                .background(shape.fill(theme.surfaceContainer))
                .overlay { shape.strokeBorder(theme.outlineVariant.opacity(0.35), lineWidth: 1) }
        }
    }
}

public extension View {
    /// The one raised panel of a screen.
    func npPanel() -> some View { modifier(NPPanelModifier()) }
}

// MARK: - Buttons

/// The one thing to do next: the full accent. While the person is overwhelmed
/// (`npQuiet`) it steps back and looks like a secondary button.
public struct NPPrimaryButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        @Environment(\.npTheme) private var theme
        @Environment(\.npQuiet) private var quiet
        let configuration: Configuration

        var body: some View {
            if quiet {
                NPSecondaryButtonStyle().makeBody(configuration: configuration)
            } else {
                NPFilledButton(configuration: configuration, fill: theme.accentFill, ink: theme.accentInk, depth: theme.accentDeep)
            }
        }
    }
}

/// The way to the calming steps, and their own buttons: the calm colour.
public struct NPCalmButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        @Environment(\.npTheme) private var theme
        let configuration: Configuration

        var body: some View { NPFilledButton(configuration: configuration, fill: theme.calm, ink: theme.calmInk, depth: nil) }
    }
}

/// A solid button; in Signal it presses into its hard shadow (`depth`).
private struct NPFilledButton: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ButtonStyleConfiguration
    let fill: Color
    let ink: Color
    let depth: Color?

    var body: some View {
        let shape = theme.controlShape
        let drop = theme.isSignal && depth != nil ? min(4, theme.shadow) : 0
        configuration.label
            .font(theme.buttonFont)
            .foregroundStyle(ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(minHeight: 50)
            .background(shape.fill(fill))
            .offset(x: configuration.isPressed ? drop : 0, y: configuration.isPressed ? drop : 0)
            .background { if let depth, drop > 0 { shape.fill(depth).offset(x: drop, y: drop) } }
            .padding([.trailing, .bottom], drop)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed && drop == 0 ? 0.85 : 1) : 0.45)
            .animation(theme.animates ? .easeOut(duration: 0.12) : nil, value: configuration.isPressed)
    }
}

/// Everything else that is a button and needs an edge.
public struct NPSecondaryButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        @Environment(\.npTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        let configuration: Configuration

        var body: some View {
            let shape = theme.controlShape
            configuration.label
                .font(theme.buttonFont)
                .foregroundStyle(theme.onSurface)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(minHeight: 48)
                .background(shape.fill(configuration.isPressed ? theme.surfaceHigh : Color.clear))
                .overlay(shape.strokeBorder(theme.isSignal ? theme.control : theme.outline.opacity(0.6), lineWidth: 1))
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.45)
        }
    }
}

/// A word that does something: Edit, Change, Not now. Without the accent while
/// the person is overwhelmed.
public struct NPTextButtonStyle: ButtonStyle {
    let destructive: Bool
    public init(destructive: Bool = false) { self.destructive = destructive }

    public func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, destructive: destructive) }

    private struct Face: View {
        @Environment(\.npTheme) private var theme
        @Environment(\.npQuiet) private var quiet
        @Environment(\.isEnabled) private var isEnabled
        let configuration: Configuration
        let destructive: Bool

        var body: some View {
            configuration.label
                .font(theme.buttonFont)
                .foregroundStyle(destructive ? theme.error : quiet ? theme.onSurfaceVariant : theme.accentText)
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Rectangle())
                .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
        }
    }
}

/// A whole row or cover that can be tapped: it dims while it is pressed.
public struct NPRowButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

public extension ButtonStyle where Self == NPPrimaryButtonStyle {
    static var npPrimary: NPPrimaryButtonStyle { NPPrimaryButtonStyle() }
}

public extension ButtonStyle where Self == NPSecondaryButtonStyle {
    static var npSecondary: NPSecondaryButtonStyle { NPSecondaryButtonStyle() }
}

public extension ButtonStyle where Self == NPCalmButtonStyle {
    static var npCalm: NPCalmButtonStyle { NPCalmButtonStyle() }
}

public extension ButtonStyle where Self == NPTextButtonStyle {
    static var npText: NPTextButtonStyle { NPTextButtonStyle() }
}

public extension ButtonStyle where Self == NPRowButtonStyle {
    static var npRow: NPRowButtonStyle { NPRowButtonStyle() }
}

public extension NPTheme {
    /// The shape of buttons and fields in this skin.
    var controlShape: RoundedRectangle { RoundedRectangle(cornerRadius: isSignal ? radiusControl : 14, style: .continuous) }
}

/// Icon and title for a button. (A `Label` inside a Form row takes the row's
/// icon column, which pulls a button's contents apart.)
public struct NPButtonLabel: View {
    private let title: String
    private let systemImage: String

    public init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).imageScale(.medium).accessibilityHidden(true)
            Text(title)
        }
    }
}

/// A round button with only a symbol (Listen, Send).
public struct NPRoundButton: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    private let symbol: String
    private let label: String
    private let filled: Bool
    private let action: () -> Void

    public init(_ symbol: String, label: String, filled: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.filled = filled
        self.action = action
    }

    public var body: some View {
        let loud = filled && isEnabled // until there is something to send, its symbol still reads
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(loud ? theme.accentInk : theme.selectedInk)
                .frame(width: 48, height: 48)
                .background(Circle().fill(loud ? theme.accentFill : theme.selected))
                .contentShape(Circle())
                .opacity(isEnabled ? 1 : 0.6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Sections

/// A section of a page: its title in words, something short beside it, and
/// below that whatever it holds. Never boxed; space keeps sections apart.
public struct NPSection<Trailing: View, Content: View>: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    private let title: String
    private let note: String?
    private let trailing: Trailing
    private let content: Content

    public init(_ title: String, note: String? = nil, @ViewBuilder trailing: () -> Trailing, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.trailing = trailing()
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // With large text the button goes under the title: nothing is squeezed.
            let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            line {
                NPSectionTitle(title, note: note)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                trailing
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public extension NPSection where Trailing == EmptyView {
    init(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, note: note, trailing: { EmptyView() }, content: content)
    }
}

/// A section's title, with the short fact that belongs to it ("1 of 3 done").
public struct NPSectionTitle: View {
    @Environment(\.npTheme) private var theme
    private let title: String
    private let note: String?

    public init(_ title: String, note: String? = nil) {
        self.title = title
        self.note = note
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(theme.sectionTitle).foregroundStyle(theme.onSurface)
            if let note { Text(note).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The line between two rows.
public struct NPHairline: View {
    @Environment(\.npTheme) private var theme
    public init() {}
    public var body: some View { Rectangle().fill(theme.hairline).frame(height: 1).accessibilityHidden(true) }
}

/// A page's or a sheet's title in its bar, in the skin's face.
public struct NPBarTitle: ToolbarContent {
    private let text: String
    public init(_ text: String) { self.text = text }

    public var body: some ToolbarContent {
        ToolbarItem(placement: .principal) { Words(text: text) }
    }

    private struct Words: View {
        @Environment(\.npTheme) private var theme
        let text: String
        var body: some View {
            Text(text).font(theme.font(.displaySemi, size: 17, relativeTo: .headline)).foregroundStyle(theme.onSurface)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

// MARK: - Choices

/// A selectable chip. Chosen: the tint, a tick and the VoiceOver trait, never
/// colour alone.
public struct NPChip: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    private let label: String
    private let selected: Bool
    private let symbol: String?
    private let accessibilityText: String?
    private let action: () -> Void

    public init(_ label: String, selected: Bool = false, symbol: String? = nil, accessibilityLabel: String? = nil,
                action: @escaping () -> Void) {
        self.label = label
        self.selected = selected
        self.symbol = symbol
        self.accessibilityText = accessibilityLabel
        self.action = action
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(theme.radiusControl, 24), style: .continuous)
        Button(action: action) {
            HStack(spacing: 6) {
                if selected || symbol != nil {
                    Image(systemName: selected ? "checkmark" : symbol ?? "").font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(label).font(theme.font(.bodyMedium, size: 15, relativeTo: .callout)).multilineTextAlignment(.center)
            }
            .foregroundStyle(selected ? theme.selectedInk : theme.onSurface)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minWidth: 48, minHeight: 48)
            .background(shape.fill(selected ? theme.selected : Color.clear))
            .overlay(shape.strokeBorder(selected ? theme.selectedLine : theme.outline.opacity(0.6), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.npRow)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(accessibilityText ?? label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One of a few, as chips that wrap, under what they choose. Each chip reads
/// "Title: Option".
public struct NPChoiceRow<Value: Hashable>: View {
    @Environment(\.npTheme) private var theme
    private let title: String
    private let options: [(value: Value, label: String)]
    private let selection: Value
    private let onSelect: (Value) -> Void

    public init(_ title: String, options: [(value: Value, label: String)], selection: Value, onSelect: @escaping (Value) -> Void) {
        self.title = title
        self.options = options
        self.selection = selection
        self.onSelect = onSelect
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(theme.rowTitle).foregroundStyle(theme.onSurface).accessibilityHidden(true)
            NPFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    NPChip(option.label, selected: option.value == selection, accessibilityLabel: "\(title): \(option.label)") {
                        if option.value != selection { onSelect(option.value) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A colour with its name under it.
public struct NPSwatch: View {
    @Environment(\.npTheme) private var theme
    private let hex: String
    private let name: String
    private let selected: Bool
    private let action: () -> Void

    public init(hex: String, name: String, selected: Bool, action: @escaping () -> Void) {
        self.hex = hex
        self.name = name
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(Color(token: hex)).frame(width: 36, height: 36)
                    Circle().strokeBorder(theme.onSurface.opacity(0.2), lineWidth: 1).frame(width: 36, height: 36)
                    if selected {
                        Circle().strokeBorder(theme.onSurface, lineWidth: 2).frame(width: 46, height: 46)
                        Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(Color(token: Tokens.palFaceInk(hex)))
                    }
                }
                .frame(width: 48, height: 48)
                Text(name).font(theme.footnote).foregroundStyle(selected ? theme.onSurface : theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
            }
            .frame(minWidth: 64, alignment: .top)
        }
        .buttonStyle(.npRow)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

public extension View {
    /// The skin's switch colour.
    func npToggleTint() -> some View { modifier(NPToggleTint()) }
}

private struct NPToggleTint: ViewModifier {
    @Environment(\.npTheme) private var theme
    func body(content: Content) -> some View { content.tint(theme.accentFill) }
}

// MARK: - Fields

public extension String {
    /// "give or take" → "Give or take".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

public extension View {
    /// For a page that starts with its title: a narrow window on an iPad has its
    /// own buttons there. (A navigation stack doesn't hand it on to its pages.)
    func npClearOfWindowButtons() -> some View { modifier(NPWindowButtonsRoom()) }
}

private struct NPWindowButtonsRoom: ViewModifier {
    @Environment(\.horizontalSizeClass) private var width

    func body(content: Content) -> some View {
        content.safeAreaPadding(.top, UIDevice.current.userInterfaceIdiom == .pad && width == .compact ? 20 : 0)
    }
}

public extension NPTheme {
    /// What an empty field asks for. (The system's own grey is too faint.)
    func prompt(_ text: String) -> Text { Text(text).foregroundStyle(onSurfaceVariant) }
}

/// A field to write in. VoiceOver says its name also when there are words in
/// it. With `lines` it grows with them (Return is then `npReturn`).
public struct NPField: View {
    @Environment(\.npTheme) private var theme
    private let name: String
    @Binding private var text: String
    private let prompt: String
    private let lines: ClosedRange<Int>?

    public init(_ name: String, text: Binding<String>, prompt: String, lines: ClosedRange<Int>? = nil) {
        self.name = name
        _text = text
        self.prompt = prompt
        self.lines = lines
    }

    public var body: some View {
        TextField(name, text: $text, prompt: theme.prompt(prompt), axis: lines == nil ? .horizontal : .vertical)
            .lineLimit(lines ?? 1...1)
            .accessibilityLabel(name) // on the words themselves: the box of one that grows would say it too
            .npField()
    }
}

public extension View {
    /// A text field in the skin's shape; `invalid` marks its edge (the words
    /// about it stand under the field).
    func npField(invalid: Bool = false) -> some View { modifier(NPFieldModifier(invalid: invalid)) }

    /// A field that grows (`axis: .vertical`) takes Return as a new line. With
    /// this, Return after the last word does `action` instead.
    func npReturn(in text: Binding<String>, perform action: @escaping () -> Void) -> some View {
        onChange(of: text.wrappedValue) { old, new in
            guard let words = ReturnKey.pressed(old, new) else { return }
            text.wrappedValue = words
            action()
        }
    }
}

private struct NPFieldModifier: ViewModifier {
    @Environment(\.npTheme) private var theme
    let invalid: Bool
    @FocusState private var typing: Bool

    func body(content: Content) -> some View {
        let shape = theme.controlShape
        content
            .focused($typing)
            .font(theme.bodyFont)
            .foregroundStyle(theme.onSurface)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 50)
            // The whole box takes the tap, not only the line of text in it.
            .background { shape.fill(theme.surfaceLow).onTapGesture { typing = true }.accessibilityHidden(true) }
            .overlay(shape.strokeBorder(invalid ? theme.error : theme.outline, lineWidth: invalid ? 2 : 1))
    }
}

// MARK: - Undo

/// What was deleted, and the way back, for 6 seconds. Put it at the bottom of
/// a screen; VoiceOver hears it, and while VoiceOver runs it stays.
public struct NPUndoBar: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    private let undo: NPUndo

    public init(_ undo: NPUndo) { self.undo = undo }

    public var body: some View {
        if let offer = undo.offer {
            HStack(spacing: 12) {
                Text(offer.text).font(theme.bodyFont).foregroundStyle(theme.surface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Undo") { undo.take() }
                    .font(theme.buttonFont)
                    .foregroundStyle(theme.surface)
                    .underline()
                    .frame(minWidth: 48, minHeight: 48)
                    .contentShape(Rectangle())
                    .buttonStyle(.npRow)
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.vertical, 2)
            .background(theme.controlShape.fill(theme.onSurface))
            .frame(maxWidth: 520)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .accessibilityElement(children: .contain)
            .task(id: offer.id) {
                AccessibilityNotification.Announcement("\(offer.text) Undo is at the bottom of the screen.").post()
                guard !voiceOver, (try? await Task.sleep(for: .seconds(6))) != nil else { return }
                undo.pass(offer)
            }
            .transition(.opacity)
        }
    }
}

/// Holds the last thing that can be undone on a screen.
@MainActor
@Observable
public final class NPUndo {
    public struct Offer {
        let id = UUID()
        let text: String
        let back: @MainActor () -> Void
    }

    public private(set) var offer: Offer?

    public init() {}

    /// "Deleted “Buy filters”." and what brings it back.
    public func deleted(_ text: String, back: @escaping @MainActor () -> Void) { offer = Offer(text: text, back: back) }

    func take() {
        offer?.back()
        offer = nil
    }

    func pass(_ old: Offer) { if offer?.id == old.id { offer = nil } }
}

// MARK: - Layout

/// Lays children out in rows, wrapping to the next line when full.
public struct NPFlowLayout: Layout {
    public var spacing: CGFloat
    public var lineSpacing: CGFloat

    public init(spacing: CGFloat = 8, lineSpacing: CGFloat = 8) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews)
        let widest = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width.map { min($0, widest) } ?? widest, height: height)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews) {
            var x = bounds.minX
            for item in row.items {
                subviews[item.index].place(at: CGPoint(x: x, y: y + (row.height - item.size.height) / 2), proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (i, view) in subviews.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            // Wider than a whole line (large text): it wraps inside.
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if !row.items.isEmpty, needed > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append((i, size))
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

// MARK: - Preview

private struct PrimitivesGallery: View {
    @Environment(\.npTheme) private var theme
    @State private var choice = "Calm"
    @State private var on = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                NPFieldBand().frame(height: 120)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Deep work at 10:00").font(theme.sectionTitle)
                    Text("In 25 minutes, give or take 30.").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                    HStack { Button("Done") {}.buttonStyle(.npPrimary); Button("Skip today") {}.buttonStyle(.npText) }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .npPanel()
                NPSection("Minimum day", note: "1 of 3 done", trailing: { Button("Edit") {}.buttonStyle(.npText) }) {
                    Text("A row").font(theme.bodyFont)
                    NPHairline()
                }
                NPChoiceRow("Motion", options: ["Still", "Calm", "Lively", "Wild"].map { ($0, $0) }, selection: choice) { choice = $0 }
                HStack(alignment: .top) {
                    NPSwatch(hex: theme.palette.accentFill, name: "Signal red", selected: true) {}
                    NPSwatch(hex: "#2EC7F0", name: "Ice", selected: false) {}
                    NPRoundButton("headphones", label: "Listen") {}
                }
                Button("Open the calming steps") {}.buttonStyle(.npCalm)
                Toggle("A switch", isOn: $on).npToggleTint()
            }
            .padding(20)
        }
        .foregroundStyle(theme.onSurface)
        .background(NPBackground())
    }
}

#Preview("Parts, Classic") { PrimitivesGallery().npTheme(.classic) }

#Preview("Parts, Signal") { PrimitivesGallery().npTheme(.signal) }
