import NPCore
import NPDay
import NPDayViews
import NPTheme
import SwiftUI

/// The calming steps (TIPP): the whole screen, one step at a time in large
/// type, the calm colour and nothing else. Talk to someone stays at the top.
/// Nothing here waits for a network or a sign-in. "I’m OK for now" asks how
/// you are, then goes back to where you were.
///
/// The app shows it in a window of its own above everything (CalmWindow), so
/// whatever was open is still there afterwards.
public struct CalmStepsView: View {
    @Environment(AppNavigator.self) private var nav
    @Environment(DayStore.self) private var day
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var page: Page = .step(0)
    @State private var stepBefore = 0
    @AccessibilityFocusState private var focus: Bool

    public init() {}

    private enum Page: Hashable {
        case step(Int)
        /// The numbers to call.
        case people
        case howAreYou
        case stay
    }

    private struct Step {
        let title: String
        let words: String
        let time: String
        var hard = false
    }

    /// The same words as in the other apps.
    private static let steps = [
        Step(title: "Cold water", words: "Splash cold water on your face, or hold something cold to your eyes and cheeks. Cold slows the heart down.",
             time: "About a minute.", hard: true),
        Step(title: "Move hard", words: "A short burst: jumping jacks, running on the spot, fast stairs. It uses up the extra energy in your body.",
             time: "Two minutes.", hard: true),
        Step(title: "Breathe out slowly", words: "In for 4, hold for 2, out for 6. A long breath out tells the body it is safe.", time: "Four minutes."),
        Step(title: "Tense and let go",
             words: "Tense one group of muscles as hard as you can for 5 seconds, then let go completely. Then the next one.", time: "Three minutes."),
    ]

    public var body: some View {
        VStack(spacing: 0) {
            top
            ScrollView {
                VStack(alignment: .leading, spacing: 24) { content }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 24)
                    .frame(maxWidth: 560, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.top)
            .id(page)
            bottom
        }
        .background(NPBackground())
        .onAppear {
            // Mock screenshots only: -NPCalmStep 3 | people | done.
            if !day.isPersistent, let ask = DebugLaunch.string("NPCalmStep") {
                page = ask == "people" ? .people : ask == "done" ? .howAreYou : .step(min(3, max(0, (Int(ask) ?? 1) - 1)))
            }
            focus = true
        }
        .onChange(of: page) { _, _ in focus = true }
    }

    private func go(_ to: Page) {
        if case .step(let i) = page { stepBefore = i }
        withAnimation(theme.answer) { page = to }
    }

    // MARK: The top: the way to a person, and the way out

    private var top: some View {
        HStack(spacing: 12) {
            if page == .people {
                word("Back to the steps", "chevron.left") { go(.step(stepBefore)) }
            } else {
                word("Talk to someone", "phone") { go(.people) }
            }
            Spacer(minLength: 0)
            Button { nav.calmOpen = false } label: {
                Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel("Close the calming steps")
            .keyboardShortcut(.cancelAction)
        }
        .font(theme.buttonFont)
        .foregroundStyle(theme.calm)
        .buttonStyle(.npRow)
        .padding(.leading, 24)
        .padding(.trailing, 12)
        .padding(.top, 8)
    }

    private func word(_ text: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(text)
            }
            .frame(minHeight: 48)
        }
    }

    // MARK: The middle

    private func title(_ text: String) -> some View {
        Text(text).font(theme.pageTitle()).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($focus)
    }

    private func words(_ text: String) -> some View {
        Text(text).font(theme.font(.body, size: 22, relativeTo: .title2)).lineSpacing(6).foregroundStyle(theme.onSurface)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .step(let i):
            let step = Self.steps[i]
            title(step.title)
            words(step.words)
            Text(step.hard ? "\(step.time) Skip this one if you have a heart condition or it doesn’t feel safe." : step.time)
                .font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            if i == 2 { BreathingGuide() }
        case .people:
            title("Talk to someone")
            HelpLinesList()
        case .howAreYou:
            title("How are you now?")
            CheckInControl(current: nil) { state in
                if state == .red { go(.stay) } else { Task { await leave() } }
            }
        case .stay:
            title("That’s okay")
            words("Stay as long as you need. Nothing else is needed from you.")
        }
    }

    /// The check-in stays in sight for a moment before the steps go.
    private func leave() async {
        try? await Task.sleep(for: .milliseconds(600))
        nav.calmOpen = false
    }

    // MARK: The bottom: where you are, Back and Next

    private var bottom: some View {
        let big = typeSize.isAccessibilitySize
        let row = big ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
        return VStack(spacing: 16) {
            switch page {
            case .step(let i):
                HStack(spacing: 10) {
                    ForEach(Self.steps.indices, id: \.self) { k in
                        Circle().fill(k == i ? theme.calm : Color.clear).overlay(Circle().strokeBorder(theme.calm, lineWidth: 2))
                            .frame(width: 12, height: 12)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(i + 1) of \(Self.steps.count)")
                row {
                    if i > 0 { Button { go(.step(i - 1)) } label: { Text("Back").frame(maxWidth: .infinity) }.buttonStyle(.npSecondary) }
                    if i < Self.steps.count - 1 {
                        Button { go(.step(i + 1)) } label: { Text("Next").frame(maxWidth: .infinity) }
                            .buttonStyle(.npCalm)
                            .keyboardShortcut(.defaultAction)
                    } else {
                        Button { go(.howAreYou) } label: { Text("I’m OK for now").frame(maxWidth: .infinity) }.buttonStyle(.npCalm)
                    }
                }
            case .people: EmptyView()
            case .howAreYou: Button("Not now") { nav.calmOpen = false }.buttonStyle(CalmWord())
            case .stay:
                Button { go(.step(0)) } label: { Text("Start the steps again").frame(maxWidth: .infinity) }.buttonStyle(.npCalm)
                Button("I’m OK for now") { nav.calmOpen = false }.buttonStyle(CalmWord())
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 560)
    }
}

/// A word to tap, in the calm colour.
private struct CalmWord: ButtonStyle {
    @Environment(\.npTheme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(theme.buttonFont).foregroundStyle(theme.calm).frame(minWidth: 48, minHeight: 48)
            .contentShape(Rectangle()).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The breathing guide: in 4, hold 2, out 6, as a circle that grows and
/// shrinks, or, with motion off, a still circle with the count. It starts when
/// the person says so; the phases can be felt and spoken.
struct BreathingGuide: View {
    @Environment(\.npTheme) private var theme
    @AppStorage("np.calm.haptics") private var felt = false
    @AppStorage("np.calm.voice") private var spoken = false
    @State private var startedAt: Date?
    @State private var speaker = NPSpeaker()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                startedAt = startedAt == nil ? Date() : nil
                if startedAt == nil { speaker.stop() } else if spoken { say("Breathe in") }
            } label: {
                TimelineView(.animation(minimumInterval: theme.animates ? 1.0 / 30 : 0.5, paused: startedAt == nil)) { ctx in
                    let now = startedAt.map { Breath(at: ctx.date.timeIntervalSince($0)) }
                    circle(now)
                        .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: now?.beat) { _, new in felt && new != nil }
                        .onChange(of: now?.phase) { _, phase in
                            guard let phase else { return }
                            if spoken { say(phase) }
                            AccessibilityNotification.Announcement(phase).post()
                        }
                }
                .frame(height: 220)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Breathing guide: in for 4, hold for 2, out for 6")
            .accessibilityValue(startedAt == nil ? "Stopped" : "Running")
            .accessibilityHint(startedAt == nil ? "Starts it" : "Stops it")
            .accessibilityAddTraits(.isButton)
            VStack(spacing: 0) {
                Toggle("Feel each second", isOn: $felt).frame(minHeight: 48)
                NPHairline()
                Toggle("Hear the phases", isOn: $spoken).frame(minHeight: 48)
            }
            .font(theme.bodyFont)
            .foregroundStyle(theme.onSurface)
            .tint(theme.calm)
        }
        .onDisappear { speaker.stop() }
    }

    private func say(_ phase: String) { speaker.say(phase, rate: 0.42) }

    private func circle(_ now: Breath?) -> some View {
        let size = 200 * (theme.animates ? now?.size ?? 0.6 : 0.8)
        return ZStack {
            Circle().strokeBorder(theme.calm.opacity(0.35), lineWidth: 1).frame(width: 200, height: 200)
            Circle().fill(theme.calm.opacity(0.22)).overlay(Circle().strokeBorder(theme.calm, lineWidth: 2)).frame(width: size, height: size)
            VStack(spacing: 2) {
                Text(now?.phase ?? "Tap to start").font(theme.font(.bodySemi, size: 18, relativeTo: .headline))
                if let now { Text("\(now.left)").font(theme.font(.mono, size: 28, relativeTo: .title)).monospacedDigit() }
            }
            .foregroundStyle(theme.onSurface)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2) // it stays inside the circle
        }
        .contentShape(Circle())
    }
}

/// Where a breath is after `at` seconds.
struct Breath {
    let phase: String
    /// Seconds left in the phase.
    let left: Int
    /// The circle, 0.55 to 1.
    let size: CGFloat
    /// Goes up every second.
    let beat: Int

    init(at t: TimeInterval) {
        func ease(_ p: Double) -> CGFloat { CGFloat(0.5 - 0.5 * cos(min(1, max(0, p)) * .pi)) }
        let x = max(0, t).truncatingRemainder(dividingBy: 12)
        beat = Int(max(0, t))
        if x < 4 {
            (phase, left, size) = ("Breathe in", Int((4 - x).rounded(.up)), 0.55 + 0.45 * ease(x / 4))
        } else if x < 6 {
            (phase, left, size) = ("Hold", Int((6 - x).rounded(.up)), 1)
        } else {
            (phase, left, size) = ("Breathe out", Int((12 - x).rounded(.up)), 1 - 0.45 * ease((x - 6) / 6))
        }
    }
}

#Preview("Calm") { HomePreview(theme: .classic) { CalmStepsView() } }
