import NPCore
import NPDay
import NPTheme
import SwiftUI

/// The check-in: a slider from fine to overwhelmed, and its three words below
/// it as buttons. Drag anywhere on the line, or tap a word. The region it
/// rests in is the state; the exact place is kept too. Where a word was tapped
/// the knob rests in the middle of its region.
///
/// VoiceOver, a switch and the keyboard use the three buttons, which say
/// everything the line does. Being overwhelmed never opens anything by itself:
/// whoever shows the control offers the calming steps (`onCheckIn`).
public struct CheckInControl: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(DayStore.self) private var day

    private let current: CheckIn?
    private let onCheckIn: (NervousState) -> Void

    @State private var live: Double?
    @State private var width: CGFloat = 0
    @State private var sideways: Bool?
    @State private var settled = 0
    @GestureState private var touching = false

    /// `current`: the check-in that counts now; nil shows a line without a knob.
    public init(current: CheckIn?, onCheckIn: @escaping (NervousState) -> Void = { _ in }) {
        self.current = current
        self.onCheckIn = onCheckIn
    }

    private static let edges = [0, NervousState.lowerEdge, NervousState.upperEdge, 1]
    private let knob: CGFloat = 32
    private var level: Double? { live ?? NervousState.sliderLevel(state: current?.state, level: current?.level) }
    private var state: NervousState? { level.map(NervousState.forLevel) }

    public var body: some View {
        // The line can be touched well above and below what is drawn of it.
        VStack(spacing: -6) {
            line.accessibilityHidden(true)
            words
        }
        .sensoryFeedback(.selection, trigger: live.map(NervousState.forLevel)) { old, new in old != nil && new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: settled)
        .animation(live == nil ? theme.answer : nil, value: level)
    }

    // MARK: The line

    private var line: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(NervousState.allCases.enumerated()), id: \.element) { i, s in
                Capsule()
                    .fill(theme.tint(s))
                    .opacity(state == s ? 1 : 0.4)
                    .frame(width: max(0, CGFloat(Self.edges[i + 1] - Self.edges[i]) * width - 4), height: state == s ? 10 : 6)
                    .offset(x: CGFloat(Self.edges[i]) * width + 2)
            }
            if let level, let state {
                let x = CGFloat(level) * width - knob / 2
                Circle()
                    .fill(theme.surface)
                    .overlay(Circle().strokeBorder(theme.tint(state), lineWidth: 3))
                    .overlay(StateGlyph(state, color: theme.tint(state), size: 12))
                    .frame(width: knob, height: knob)
                    .offset(x: min(max(0, x), max(0, width - knob)))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Rectangle())
        .onTapGesture { p in settle(at: p.x) }
        .simultaneousGesture(drag)
        .onChange(of: touching) { _, on in if !on { (live, sideways) = (nil, nil) } }
    }

    /// Sideways only: a finger that moves up or down scrolls the page.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($touching) { _, on, _ in on = true }
            .onChanged { v in
                if sideways == nil { sideways = abs(v.translation.width) >= abs(v.translation.height) }
                if sideways == true { live = place(v.location.x) }
            }
            .onEnded { v in if sideways == true { settle(at: v.location.x) } }
    }

    private func place(_ x: CGFloat) -> Double { width > 0 ? Double(min(1, max(0, x / width))) : 0.5 }

    private func settle(at x: CGFloat) {
        // Whole hundredths, like the other apps.
        let level = Double(NervousState.value(place(x))) / 100
        record(NervousState.forLevel(level), level)
    }

    private func record(_ state: NervousState, _ level: Double) {
        day.checkIn(state, level: level)
        settled += 1
        onCheckIn(state)
    }

    // MARK: The words

    private var words: some View {
        let big = typeSize.isAccessibilitySize
        let row = big ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 4))
        return row {
            ForEach(NervousState.allCases, id: \.self) { s in
                let on = state == s
                Button {
                    record(s, s.middleLevel)
                } label: {
                    let face = big ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 6))
                    face {
                        StateGlyph(s, color: on ? theme.selectedInk : theme.tint(s), size: 14)
                        Text(s.label)
                            .font(theme.font(on ? .bodySemi : .bodyMedium, size: 15, relativeTo: .callout))
                            .foregroundStyle(on ? theme.selectedInk : theme.onSurface)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, big ? 16 : 2)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: big ? .leading : .center)
                    .background(theme.controlShape.fill(on ? theme.selected : Color.clear))
                }
                .buttonStyle(.npRow)
                .accessibilityLabel(s.label)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How are you right now?")
    }
}
