import NPCore
import NPDay
import NPTheme
import NPTokens
import SwiftUI

/// "What now?": one next step for this moment, with its reason, in the raised
/// panel. Do it, or something else.
public struct SuggestionPanel: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(AppNavigator.self) private var nav

    private let now: Date
    private let reading: PalLogic.ReadingItem?
    private let open: (PalTool) -> Void
    @State private var index = 0
    @State private var acked: String?

    /// `open`: where Pal's tools open (Home: his sheet; on his own page: right there).
    public init(now: Date, reading: PalLogic.ReadingItem?, open: @escaping (PalTool) -> Void) {
        self.now = now
        self.reading = reading
        self.open = open
    }

    public var body: some View {
        let pal = theme.appearance.pal
        let list = PalLogic.suggestions(for: day.day, now: now, reading: reading, pal: pal)
        let s = list[index % list.count]
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(s.title).font(theme.sectionTitle).foregroundStyle(theme.onSurface).accessibilityAddTraits(.isHeader)
                Text(acked == s.id ? Tokens.palSay(pal, "ack") : s.why).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
            }
            .fixedSize(horizontal: false, vertical: true)
            NPFlowLayout(spacing: 16, lineSpacing: 4) {
                if acked != s.id {
                    if s.action == .calm {
                        Button("Open the calming steps") { nav.open(.calm) }.buttonStyle(.npCalm)
                    } else {
                        Button("Do it") { act(s) }
                            .buttonStyle(.npPrimary)
                            .accessibilityHint(hint(s, pal.name))
                    }
                }
                Button("Something else") {
                    acked = nil
                    index += 1
                    let next = list[index % list.count]
                    AccessibilityNotification.Announcement("\(next.title). \(next.why)").post()
                }
                .buttonStyle(.npText)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .npPanel()
        .onChange(of: day.day.state) { _, _ in (index, acked) = (0, nil) }
    }

    private func act(_ s: PalLogic.Suggestion) {
        switch s.action {
        case .calm: nav.open(.calm)
        case .ack:
            acked = s.id
            AccessibilityNotification.Announcement(Tokens.palSay(theme.appearance.pal, "ack")).post()
        case .open(let tool): open(tool)
        case .sit(let minutes, let label, let taskID, let anchorID):
            day.startSit(minutes: minutes, label: label, taskID: taskID, anchorID: anchorID)
            open(.sit)
        case .read(let id, let minutes, let label):
            day.startSit(minutes: minutes, label: label)
            nav.open(.reader(documentID: id))
        }
    }

    private func hint(_ s: PalLogic.Suggestion, _ pal: String) -> String {
        switch s.action {
        case .calm, .ack: return ""
        case .open(let tool): return "Opens \(tool.title)"
        case .sit(let m, _, _, _): return "Starts \(m) minutes with \(pal)"
        case .read(_, let m, _): return "Opens the document and starts \(m) minutes with \(pal)"
        }
    }
}
