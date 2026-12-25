import NPCore
import NPDay
import NPTheme
import SwiftUI

/// Quiet company for 10, 25 or 45 minutes: a calm clock (minutes, not ticking
/// seconds), a question now and then, and room for a note at the end.
struct SitPanel: View {
    @Environment(DayStore.self) private var day

    var body: some View {
        if let sit = day.day.sit {
            if sit.isRunning { SitRunning(sit: sit) } else { SitEnded(sit: sit) }
        } else {
            SitPicker()
        }
    }
}

private struct SitPicker: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(DayStore.self) private var day
    @State private var label = ""
    @FocusState private var writing: Bool

    var body: some View {
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 16) {
            TextField("What you’re working on, optional", text: $label, prompt: theme.prompt("What are you working on? (optional)"), axis: .vertical)
                .lineLimit(1...3)
                .npField()
                .focused($writing)
                .submitLabel(.done)
                .npReturn(in: $label) { writing = false }
                .onChange(of: label) { _, t in if t.count > 120 { label = String(t.prefix(120)) } }
            row {
                ForEach(PalLogic.sitLengths, id: \.self) { m in
                    Button { day.startSit(minutes: m, label: label) } label: {
                        VStack(spacing: 2) {
                            Text("\(m)").font(theme.pageTitle()).foregroundStyle(theme.onSurface)
                            Text("minutes").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity, minHeight: 88)
                        .background(theme.controlShape.fill(theme.surfaceContainer))
                        .overlay(theme.controlShape.strokeBorder(theme.isSignal ? theme.control : theme.outline.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.npRow)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Start \(m) minutes")
                    .accessibilityAddTraits(.isButton)
                }
            }
            if let last = day.day.sitNotes.first {
                Text("Last time: \(last.minutes) minutes\(last.note.isEmpty ? "." : ". \(last.note)")")
                    .font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SitRunning: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    let sit: SitSession
    @State private var notReally = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { ctx in
            let left = sit.leftLabel(at: ctx.date)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(left.capitalizedFirst)
                        .font(theme.font(.displaySemi, size: 34, relativeTo: .largeTitle)).tracking(theme.displayTracking)
                        .foregroundStyle(theme.onSurface)
                    if !sit.label.isEmpty { Text(sit.label).font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                ProgressView(value: sit.fractionDone(at: ctx.date)).tint(theme.accentText).accessibilityHidden(true)
                if sit.checkIn == .asked {
                    question
                } else {
                    Button("I’m done") { day.endSit() }.buttonStyle(.npSecondary)
                }
                if day.sitReminder == .off { remindersOff }
            }
        }
        .onAppear { day.refreshSitReminder() }
    }

    /// Pal asks beside his face; the answers are here. Either one is fine.
    @ViewBuilder private var question: some View {
        if notReally { Text("That’s okay. Stop here, or keep going?").font(theme.bodyFont).foregroundStyle(theme.onSurface) }
        NPFlowLayout(spacing: 12, lineSpacing: 8) {
            if notReally {
                Button("Keep going") { day.answerSitCheckIn(.no); notReally = false }.buttonStyle(.npSecondary)
                Button("Stop here") { day.endSit() }.buttonStyle(.npSecondary)
            } else {
                Button("Still going") { day.answerSitCheckIn(.yes) }.buttonStyle(.npPrimary)
                Button("Not really") {
                    notReally = true
                    announce("That’s okay. Stop here, or keep going?")
                }
                .buttonStyle(.npSecondary)
            }
        }
    }

    /// The app can't call time once it is closed; its own clock still does while it is open.
    private var remindersOff: some View {
        SettingsNote("Notifications are off for NeuroPal, so the end only shows while the app is open.")
    }
}

/// Something this device doesn't allow, and the way to change it.
private struct SettingsNote: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.openURL) private var openURL
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.npText)
        }
    }
}

private struct SitEnded: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    let sit: SitSession
    @State private var note = ""

    private var summary: String {
        let minutes = sit.endReason == .time ? sit.minutes : sit.minutesSpent
        let length = "\(minutes) \(minutes == 1 ? "minute" : "minutes")"
        return sit.endReason == .time ? "That was \(length)." : "You stopped after \(length). That counts."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NPSectionTitle(summary, note: sit.label.isEmpty ? nil : sit.label)
            if let task = day.day.tasks.first(where: { $0.id == sit.taskID }) {
                let done = day.day.isDone(task)
                NPChip(task.title, selected: done, symbol: "circle", accessibilityLabel: "Done: \(task.title)") { day.toggleTask(task.id) }
            }
            TextField("What did you do?", text: $note, prompt: theme.prompt("What did you do?"), axis: .vertical)
                .lineLimit(3...6)
                .npField()
                .onChange(of: note) { _, t in if t.count > 500 { note = String(t.prefix(500)) } }
            NPFlowLayout(spacing: 16, lineSpacing: 8) {
                Button("Save") {
                    day.saveSitNote(note)
                    announce("Saved.")
                }
                .buttonStyle(.npPrimary)
                .disabled(note.allSatisfy(\.isWhitespace))
                Button("Not now") { day.clearSit() }.buttonStyle(.npText)
            }
        }
    }
}
