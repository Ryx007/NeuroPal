import NPCore
import NPDay
import NPTheme
import SwiftUI

public extension NPTheme {
    /// The colour of a check-in state. Never used alone: its shape and its word come with it.
    func tint(_ state: NervousState?) -> Color {
        switch state {
        case .green: return calm
        case .yellow: return tertiary
        case .red: return error
        case nil: return outline
        }
    }
}

public enum DayWords {
    /// "8:30" or "08:30", as the person's device writes times.
    public static func clock(_ a: DayAnchor, on day: Date = Date()) -> String {
        DayData.date(of: a, on: day).formatted(date: .omitted, time: .shortened)
    }

    /// "In 25 minutes", "In about 2 hours", "Now".
    public static func when(_ a: DayAnchor, now: Date) -> String {
        let m = DayData.minutesUntil(a, now: now)
        if m <= 0 { return "Now" }
        if m < 60 { return "In \(m) \(m == 1 ? "minute" : "minutes")" }
        let h = Int((Double(m) / 60).rounded())
        return "In about \(h) \(h == 1 ? "hour" : "hours")"
    }

    /// "In 25 minutes, give or take 30." / "Now, give or take 30 minutes."
    public static func until(_ a: DayAnchor, now: Date) -> String {
        guard a.flex > 0 else { return "\(when(a, now: now)), on time." }
        let m = DayData.minutesUntil(a, now: now)
        return "\(when(a, now: now)), give or take \(window(a.flex, unit: m <= 0 || m >= 60))."
    }

    /// "30 minutes", "an hour"; without its unit where the sentence has it already.
    public static func window(_ minutes: Int, unit: Bool = true) -> String {
        switch minutes {
        case 60: return "an hour"
        case 90: return "an hour and a half"
        case 120: return "two hours"
        default: return unit ? "\(minutes) minutes" : "\(minutes)"
        }
    }
}

/// Pal's careful answer to something that sounds like a crisis: his words, the
/// calming steps, and people to call. Needs no connection.
public struct CrisisAnswer: View {
    @Environment(\.npTheme) private var theme
    @Environment(AppNavigator.self) private var nav
    private let text: String

    public init(_ text: String = PalLogic.crisisReply) { self.text = text }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(text).font(theme.bodyFont).foregroundStyle(theme.onSurface)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("\(theme.appearance.pal.name): \(text)")
            Button { nav.open(.calm) } label: { NPButtonLabel("Open the calming steps", systemImage: "leaf") }
                .buttonStyle(.npCalm)
            HelpLinesList()
        }
        .frame(maxWidth: 560, alignment: .leading)
    }
}

/// One quiet line where something the person wrote sounded like it was about
/// themselves: the calming steps, and someone to call. Nothing is sent.
public struct CalmLine: View {
    @Environment(AppNavigator.self) private var nav
    @Environment(\.openURL) private var openURL

    public init() {}

    public var body: some View {
        NPFlowLayout(spacing: 12, lineSpacing: 8) {
            Button { nav.open(.calm) } label: { NPButtonLabel("Calming steps", systemImage: "leaf") }.buttonStyle(.npCalm)
            ForEach(HelpLines.all) { line in
                Button { if let url = line.url { openURL(url) } } label: { NPButtonLabel("Call \(line.number)", systemImage: "phone") }
                    .buttonStyle(.npSecondary)
                    .accessibilityLabel("Call \(line.name), \(line.number)")
            }
        }
    }
}

/// The people to call, each a button that calls. Works without a connection.
public struct HelpLinesList: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.openURL) private var openURL

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(HelpLines.all) { line in
                Button {
                    if let url = line.url { openURL(url) }
                } label: {
                    HStack(spacing: 16) {
                        Image(systemName: "phone.fill").font(.system(size: 18)).foregroundStyle(theme.calm).frame(width: 28)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(line.name) \(line.number)").font(theme.rowTitle).foregroundStyle(theme.onSurface)
                            Text(line.note).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.vertical, 12)
                    .frame(minHeight: 60)
                }
                .buttonStyle(.npRow)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Call \(line.name), \(line.number)")
                .accessibilityValue(line.note)
                .accessibilityAddTraits(.isButton)
                NPHairline()
            }
            Text(HelpLines.elsewhere).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
    }
}
