import NPCore
import NPDay
import NPDayViews
import NPTheme
import SwiftUI
import UIKit

/// All anchors of the day: tap one to change it, tick it off, swipe or hold
/// for the rest, add new ones.
struct AnchorsView: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(\.dismiss) private var dismiss
    @State private var editing: HomeSheet?
    @State private var undo = NPUndo()

    var body: some View {
        NavigationStack {
            List {
                if day.day.anchors.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Something that happens at a time: meds, a break, a study block.")
                            .font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant)
                        Button("Add an anchor") { editing = .anchor(nil) }.buttonStyle(.npPrimary)
                    }
                    .padding(.vertical, 12)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
                ForEach(day.day.anchors) { a in
                    AnchorRow(anchor: a, edit: { editing = .anchor(a) }, remove: { remove(a) })
                }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(theme.hairline)
                if day.day.anchors.contains(where: { day.day.rings($0.id) }) {
                    RemindersOffNote().listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(NPBackground())
            .overlay(alignment: .bottom) { NPUndoBar(undo) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                NPBarTitle("Anchors")
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add an anchor", systemImage: "plus") { editing = .anchor(nil) }.keyboardShortcut("n", modifiers: .command)
                }
            }
            .sheet(item: $editing) { which in
                if case .anchor(let a) = which { AnchorFormView(anchor: a, deleted: offerUndo).npTheme(theme) }
            }
            .onAppear { day.refreshAnchorReminders() }
        }
    }

    private func remove(_ a: DayAnchor) {
        if let gone = day.removeAnchor(a.id) { offerUndo(gone) }
    }

    private func offerUndo(_ gone: DayAnchor) {
        undo.deleted("Deleted “\(PalLogic.shorten(gone.title, 28))”.") { day.restoreAnchor(gone) }
    }
}

private struct AnchorRow: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(DayStore.self) private var day
    /// Room for "10:00 AM", so that the names stand under each other.
    @ScaledMetric(relativeTo: .body) private var clock: CGFloat = 84
    let anchor: DayAnchor
    let edit: () -> Void
    let remove: () -> Void

    var body: some View {
        let status = day.day.status(of: anchor)
        let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 4) {
            Button(action: edit) {
                line {
                    Text(DayWords.clock(anchor)).font(theme.rowTitle).monospacedDigit().foregroundStyle(theme.onSurfaceVariant)
                        .frame(minWidth: typeSize.isAccessibilitySize ? nil : clock, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(anchor.title).font(theme.rowTitle).strikethrough(status == .done)
                            .foregroundStyle(status == .upcoming ? theme.onSurface : theme.onSurfaceVariant)
                        if let second = second(status) {
                            Text(second).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                        }
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
            .buttonStyle(.npRow)
            Button { day.setAnchor(anchor.id, status: status == .done ? .upcoming : .done) } label: {
                Image(systemName: status == .done ? "checkmark.circle.fill" : "circle").font(.system(size: 26))
                    .foregroundStyle(status == .done ? theme.calm : theme.outline)
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.npRow)
            .accessibilityHidden(true) // an action of the row, below
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(anchor.title), \(DayWords.clock(anchor)), \(anchor.kind.label)")
        .accessibilityValue(second(status) ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, edit)
        .accessibilityActions { actions(status) }
        .contextMenu { actions(status) }
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive, action: remove)
            if status == .upcoming {
                Button("Skip today", systemImage: "forward") { day.setAnchor(anchor.id, status: .skipped) }.tint(theme.outline)
            }
        }
    }

    private func second(_ status: DayAnchor.Status) -> String? {
        switch status {
        case .done: return "Done"
        case .skipped: return "Skipped today"
        case .upcoming: return anchor.subtitle.isEmpty ? nil : anchor.subtitle
        }
    }

    @ViewBuilder private func actions(_ status: DayAnchor.Status) -> some View {
        if status == .upcoming {
            Button("Done", systemImage: "checkmark") { day.setAnchor(anchor.id, status: .done) }
            Button("Skip today", systemImage: "forward") { day.setAnchor(anchor.id, status: .skipped) }
        } else {
            Button("Not yet", systemImage: "arrow.uturn.backward") { day.setAnchor(anchor.id, status: .upcoming) }
        }
        Button("Change", systemImage: "pencil", action: edit)
        Button("Delete", systemImage: "trash", role: .destructive, action: remove)
    }
}

/// Anchors should ring and can't: says so, with the way to change it.
struct RemindersOffNote: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(DayStore.self) private var day

    var body: some View {
        switch day.anchorPermission {
        case .undecided: note("Anchors don’t ring on this \(device) yet.", "Turn on reminders") { day.askForReminders() }
        case .refused:
            note("Notifications are off for NeuroPal, so anchors don’t ring on this \(device).", "Open Settings") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
        case .allowed, .unknown: EmptyView()
        }
    }

    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    private func note(_ text: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
            Button(button, action: action).buttonStyle(.npText)
        }
        .padding(.top, 8)
    }
}

/// Add or change one anchor.
struct AnchorFormView: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(\.dismiss) private var dismiss

    private let original: DayAnchor?
    private let deleted: (DayAnchor) -> Void
    @State private var draft: AnchorDraft
    @State private var time: Date
    @State private var rings = true
    @State private var leaving = false
    @FocusState private var titleFocused: Bool

    /// `deleted`: whoever opened the form offers Undo.
    init(anchor: DayAnchor?, deleted: @escaping (DayAnchor) -> Void) {
        original = anchor
        self.deleted = deleted
        // A new one starts at the next full hour.
        let draft = anchor.map(AnchorDraft.init) ?? AnchorDraft(hour: (Calendar.current.component(.hour, from: Date()) + 1) % 24)
        _draft = State(initialValue: draft)
        _time = State(initialValue: Calendar.current.date(bySettingHour: draft.hour, minute: draft.minute, second: 0, of: Date()) ?? Date())
    }

    private var changed: Bool { edited != (original.map(AnchorDraft.init) ?? AnchorDraft(hour: draft.hour, minute: draft.minute)) }
    private var edited: AnchorDraft {
        var d = draft
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        (d.hour, d.minute) = (c.hour ?? d.hour, c.minute ?? d.minute)
        return d
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("What is it?", text: $draft.title, prompt: theme.prompt("What is it?"))
                            .focused($titleFocused)
                            .accessibilityLabel("What is it?")
                            .submitLabel(.done)
                            .frame(minHeight: 32)
                        TextField("Anything to remember", text: $draft.subtitle, prompt: theme.prompt("Anything to remember"), axis: .vertical)
                            .accessibilityLabel("Anything to remember")
                            .frame(minHeight: 32)
                    }
                    Section {
                        DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        Picker("Give or take", selection: $draft.flexMinutes) {
                            ForEach(choices, id: \.self) { m in Text(m == 0 ? "On time" : DayWords.window(m).capitalizedFirst).tag(m) }
                        }
                        Picker("Kind", selection: $draft.category) {
                            ForEach(AnchorCategory.all) { Label($0.label, systemImage: $0.symbol).tag($0.id) }
                        }
                    }
                    Section {
                        Toggle("Remind me", isOn: $rings).npToggleTint()
                        if rings { RemindersOffNote() }
                    }
                    if let original {
                        Section {
                            Button("Delete this anchor", role: .destructive) {
                                if let gone = day.removeAnchor(original.id) { deleted(gone) }
                                dismiss()
                            }
                            .foregroundStyle(theme.error)
                        }
                    }
                }
                .listRowBackground(theme.surfaceContainer)
            }
            .font(theme.bodyFont)
            .foregroundStyle(theme.onSurface)
            .scrollContentBackground(.hidden)
            .background(NPBackground())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                NPBarTitle(original == nil ? "New anchor" : "Change anchor")
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if changed { leaving = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        day.saveAnchor(edited, id: original?.id, rings: rings)
                        dismiss()
                    }
                    .disabled(draft.title.allSatisfy(\.isWhitespace))
                }
            }
            .interactiveDismissDisabled(changed)
            .confirmationDialog("Leave without saving?", isPresented: $leaving, titleVisibility: .visible) {
                Button("Don’t save", role: .destructive) { dismiss() }
                Button("Go on editing", role: .cancel) {}
            }
            .onAppear {
                if let original { rings = day.day.rings(original.id) } else { titleFocused = true }
                day.refreshAnchorReminders()
            }
        }
    }

    /// The usual windows, and the anchor's own when it is another one.
    private var choices: [Int] {
        DayAnchor.flexChoices.contains(draft.flexMinutes) ? DayAnchor.flexChoices : (DayAnchor.flexChoices + [draft.flexMinutes]).sorted()
    }
}

#Preview("Anchors") { HomePreview(theme: .classic) { AnchorsView() } }

#Preview("New anchor") { HomePreview(theme: .signal) { AnchorFormView(anchor: nil) { _ in } } }
