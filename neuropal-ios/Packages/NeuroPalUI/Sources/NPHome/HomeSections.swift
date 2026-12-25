import NPCore
import NPDay
import NPDayViews
import NPTheme
import SwiftUI

// Home's sections. A size S is one line; M is the usual form; L shows all there is.

// MARK: - Check-in

/// "How are you right now?" After a check-in it folds to one line: how it is,
/// since when, and Change. Overwhelmed: the way to the calming steps, at once.
struct CheckInSection: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(AppNavigator.self) private var nav
    let size: String
    let now: Date

    @State private var changing = false
    @State private var folding: Task<Void, Never>?
    @AccessibilityFocusState private var calmFocused: Bool
    @AccessibilityFocusState private var lineFocused: Bool

    var body: some View {
        let current = day.day.currentCheckIn(now: now)
        VStack(alignment: .leading, spacing: 12) {
            if let current, !changing {
                folded(current)
            } else {
                Text("How are you right now?").font(theme.sectionTitle).foregroundStyle(theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                CheckInControl(current: current, onCheckIn: checkedIn)
            }
            if current?.state == .red {
                Button { nav.open(.calm) } label: {
                    NPButtonLabel("Open the calming steps", systemImage: "leaf").frame(maxWidth: .infinity)
                }
                .buttonStyle(.npCalm)
                .accessibilityFocused($calmFocused)
            }
            if size == "L" { earlier }
        }
        .frame(maxWidth: 560, alignment: .leading)
    }

    private func folded(_ c: CheckIn) -> some View {
        let since = (day.day.stateSince(now: now) ?? c.at).formatted(date: .omitted, time: .shortened)
        return HStack(spacing: 12) {
            StateGlyph(c.state, color: theme.tint(c.state), size: 16)
            Text("\(c.state.label) since \(since)").font(theme.sectionTitle).foregroundStyle(theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityFocused($lineFocused)
            Spacer(minLength: 0)
            Button("Change") { withAnimation(theme.answer) { changing = true } }
                .buttonStyle(.npText)
                .accessibilityLabel("Change how you are")
        }
    }

    /// Today's check-ins before this one.
    @ViewBuilder private var earlier: some View {
        let list = day.day.checkins(on: now).dropLast().suffix(6)
        if !list.isEmpty {
            NPFlowLayout(spacing: 16, lineSpacing: 8) {
                ForEach(list) { c in
                    HStack(spacing: 6) {
                        StateGlyph(c.state, color: theme.tint(c.state), size: 10)
                        Text(c.at.formatted(date: .omitted, time: .shortened)).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Earlier today: " + list.map {
                "\($0.state.label) at \($0.at.formatted(date: .omitted, time: .shortened))"
            }.joined(separator: ", "))
        }
    }

    /// It stays open for a moment: someone still finding the right place
    /// isn't cut off.
    private func checkedIn(_ state: NervousState) {
        changing = true
        folding?.cancel()
        folding = Task {
            if state == .red {
                AccessibilityNotification.Announcement("Overwhelmed. The calming steps are right here.").post()
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled { calmFocused = true }
            }
            guard (try? await Task.sleep(for: .seconds(1.4))) != nil else { return }
            withAnimation(theme.answer) { changing = false }
            if state != .red { lineFocused = true }
        }
    }
}

// MARK: - Next anchor, or Pal's suggestion

/// The raised panel: the next timed thing of the day, or, when there is none,
/// one next step from Pal.
struct NextSection: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(DayStore.self) private var day
    @Environment(AppNavigator.self) private var nav
    let size: String
    let now: Date
    let reading: PalLogic.ReadingItem?
    let open: (HomeSheet) -> Void

    var body: some View {
        if let a = day.nextAnchor(after: now) {
            if size == "S" { line(a) } else { panel(a) }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                SuggestionPanel(now: now, reading: reading) { nav.open(.pal($0)) }
                Button(day.day.anchors.isEmpty ? "Add an anchor" : "All anchors") {
                    open(day.day.anchors.isEmpty ? .anchor(nil) : .anchors)
                }
                .buttonStyle(.npText)
            }
        }
    }

    private func panel(_ a: DayAnchor) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(a.title) at \(DayWords.clock(a, on: now))").font(theme.sectionTitle).foregroundStyle(theme.onSurface)
                    Text(DayWords.until(a, now: now)).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                    if !a.subtitle.isEmpty {
                        Text(a.subtitle).font(theme.bodyFont).foregroundStyle(theme.onSurface).padding(.top, 2)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize {
                    Image(systemName: a.kind.symbol).font(.system(size: 22)).foregroundStyle(theme.onSurfaceVariant)
                        .accessibilityHidden(true)
                }
            }
            NPFlowLayout(spacing: 16, lineSpacing: 4) {
                Button("Done") { day.setAnchor(a.id, status: .done) }
                    .buttonStyle(.npPrimary)
                    .accessibilityLabel("Done: \(a.title)")
                Button("Skip today") { day.setAnchor(a.id, status: .skipped) }
                    .buttonStyle(.npText)
                    .accessibilityLabel("Skip \(a.title) today")
                Button("All anchors") { open(.anchors) }.buttonStyle(.npText)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .npPanel()
    }

    private func line(_ a: DayAnchor) -> some View {
        LineButton(symbol: a.kind.symbol, title: a.title, value: DayWords.clock(a, on: now)) { open(.anchors) }
            .accessibilityLabel("Next: \(a.title) at \(DayWords.clock(a, on: now))")
    }
}

// MARK: - The minimum day

struct MinimumDaySection: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    let size: String
    let now: Date
    let undo: NPUndo
    var openAll: () -> Void = {}

    @State private var editing = false
    /// What is being written as a new task. "Done" takes it too.
    @State private var adding = ""

    private var note: String {
        let (all, open) = (day.day.tasks.count, day.day.openTasks(now: now).count)
        return all == 0 ? "" : open == 0 ? "All done" : "\(all - open) of \(all) done"
    }

    var body: some View {
        if size == "S" {
            LineButton(symbol: "checklist", title: "Minimum day", value: note, action: openAll)
        } else {
            let tasks = day.day.tasks
            let shown = size == "M" && !editing ? Array(tasks.prefix(3)) : tasks
            NPSection("Minimum day", note: note.isEmpty ? nil : note, trailing: {
                Button(editing ? "Done" : "Edit") {
                    if editing, day.addTask(adding) { adding = "" }
                    withAnimation(theme.answer) { editing.toggle() }
                }
                .buttonStyle(.npText)
                .accessibilityLabel(editing ? "Done editing the minimum day" : "Edit the minimum day")
            }) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { t in
                        TaskRow(task: t, done: day.day.isDone(t, now: now), editing: editing, undo: undo)
                        if t.id != shown.last?.id { NPHairline() }
                    }
                    if tasks.isEmpty && !editing {
                        Button("Pick one small thing for today") { editing = true }.buttonStyle(.npSecondary)
                    }
                    if shown.count < tasks.count {
                        Button("Show all \(tasks.count)", action: openAll).buttonStyle(.npText)
                    }
                    if editing { AddTaskRow(text: $adding).padding(.top, 8) }
                }
            }
        }
    }
}

private struct TaskRow: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    let task: DayTask
    let done: Bool
    let editing: Bool
    let undo: NPUndo
    @State private var draft = ""
    @FocusState private var renaming: Bool

    var body: some View {
        if editing {
            HStack(spacing: 8) {
                NPField("Rename \(task.title)", text: $draft, prompt: "Task")
                    .focused($renaming)
                    .submitLabel(.done)
                    .onSubmit(rename)
                    .onChange(of: renaming) { _, on in if !on { rename() } }
                    .onDisappear(perform: rename) // "Done" takes the field away while it is being written in
                Button(action: remove) {
                    Image(systemName: "trash").font(.system(size: 17)).foregroundStyle(theme.onSurfaceVariant).frame(width: 48, height: 48)
                }
                .buttonStyle(.npRow)
                .accessibilityLabel("Delete \(task.title)")
            }
            .padding(.vertical, 6)
            .onAppear { draft = task.title }
            .onChange(of: task.title) { _, t in draft = t }
        } else {
            Button { day.toggleTask(task.id) } label: {
                HStack(spacing: 12) {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 26))
                        .foregroundStyle(done ? theme.calm : theme.outline)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.title).font(theme.bodyFont).foregroundStyle(done ? theme.onSurfaceVariant : theme.onSurface).strikethrough(done)
                        if !task.subtitle.isEmpty, !done {
                            Text(task.subtitle).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.leading, -11) // the circle, not its room, stands at the page's edge
                .padding(.vertical, 4)
            }
            .buttonStyle(.npRow)
            .sensoryFeedback(.success, trigger: done) { _, now in now }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(task.title)
            .accessibilityValue(done ? "Done" : task.subtitle.isEmpty ? "Not done" : "Not done. \(task.subtitle)")
            .accessibilityAddTraits(.isToggle)
            .contextMenu { Button("Delete", systemImage: "trash", role: .destructive, action: remove) }
        }
    }

    private func rename() { day.renameTask(task.id, to: draft) }

    private func remove() {
        guard let gone = day.removeTask(task.id) else { return }
        undo.deleted("Deleted “\(PalLogic.shorten(gone.title, 28))”.") { day.restoreTask(gone) }
    }
}

private struct AddTaskRow: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        if day.day.canAddTask {
            HStack(spacing: 8) {
                NPField("New task", text: $text, prompt: "Something small")
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(add)
                Button("Add", action: add).buttonStyle(.npText).disabled(text.allSatisfy(\.isWhitespace))
            }
        } else {
            Text("Five things are plenty for one day.").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                .frame(minHeight: 48)
        }
    }

    private func add() {
        guard day.addTask(text) else { return }
        text = ""
        focused = day.day.canAddTask
    }
}

/// The whole minimum day, behind the one-line form of its section.
struct MinimumDaySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var undo = NPUndo()

    var body: some View {
        NavigationStack {
            ScrollView { MinimumDaySection(size: "L", now: Date(), undo: undo).padding(20) }
                .background(NPBackground())
                .overlay(alignment: .bottom) { NPUndoBar(undo) }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Continue reading

/// The cover, what it is, what is left, and Listen. The row opens the book.
struct ReadingSection: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppNavigator.self) private var nav
    @Environment(DayStore.self) private var day
    let size: String
    let item: PalLogic.ReadingItem
    @State private var picture: UIImage?

    private var title: String { item.progress > 0 ? "Continue reading" : "Start reading" }
    private var left: String {
        item.timeLeft ?? (item.progress > 0 ? "\(Int((item.progress * 100).rounded())) % read" : "")
    }

    var body: some View {
        if size == "S" {
            LineButton(symbol: "book", title: item.title, value: left) { nav.open(.reader(documentID: item.id)) }
                .accessibilityLabel("\(title): \(item.title). \(left)")
        } else {
            NPSection(title) {
                let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 16))
                row {
                    Button { nav.open(.reader(documentID: item.id)) } label: {
                        HStack(spacing: 16) {
                            CoverView(title: item.title, author: item.author, picture: picture)
                                .frame(width: size == "L" ? 88 : 64)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(theme.rowTitle).foregroundStyle(theme.onSurface).lineLimit(typeSize > .large ? nil : 3)
                                if let chapter = item.chapter {
                                    Text(chapter).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).lineLimit(typeSize > .large ? nil : 2)
                                }
                                if !left.isEmpty { Text(left).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant) }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.npRow)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([item.title, item.chapter, left].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ". "))
                    .accessibilityHint("Opens the document")
                    .accessibilityAddTraits(.isButton)
                    NPRoundButton("headphones", label: "Listen to \(item.title)") { nav.open(.listen(documentID: item.id)) }
                }
            }
            .task(id: item) { picture = day.isPersistent ? ReadingCover.saved(for: item.id) : nil }
        }
    }
}

// MARK: - Sit with me

/// Quiet company for a block of time; while one runs, how much is left.
struct SitSection: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(AppNavigator.self) private var nav
    let size: String
    let now: Date

    private var words: (line: String, button: String) {
        guard let sit = day.day.sit else { return ("25 minutes of quiet company while you work.", "Start") }
        if !sit.isRunning { return ("That was \(sit.minutesSpent) min. Want to note what you did?", "Open") }
        if sit.checkIn == .asked { return ("Still with it?", "Answer") }
        let left = sit.leftLabel(at: now)
        return (sit.label.isEmpty ? left : "\(left): \(sit.label)", "Open")
    }

    var body: some View {
        let (line, button) = words
        if size == "S" {
            LineButton(symbol: "timer", title: "Sit with me", value: day.day.sit?.isRunning == true ? line : "25 min") { nav.open(.pal(.sit)) }
        } else {
            NPSection("Sit with me") {
                HStack(spacing: 16) {
                    Text(line).font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(button) { nav.open(.pal(.sit)) }.buttonStyle(.npSecondary).accessibilityLabel("\(button): Sit with me")
                }
            }
        }
    }
}

// MARK: - Pal

/// Pal's face beside what he says; a tap goes to him.
struct PalSection: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(AppNavigator.self) private var nav
    let size: String
    let now: Date

    var body: some View {
        let pal = theme.appearance.pal
        let state = day.day.currentCheckIn(now: now)?.state
        let line = state == .red ? PalLogic.hello(pal, state: .red)
            : PalLogic.palLine(pal, task: day.day.openTasks(now: now).first.map { PalLogic.quoted($0.title) } ?? "your next task")
        Button { nav.open(.tab(.pal)) } label: {
            HStack(spacing: 16) {
                PalAvatar(pal: pal, palette: theme.palette, mood: PalMood(state), size: size == "S" ? 40 : 56, motion: "Still")
                Text(line).font(theme.bodyFont).foregroundStyle(theme.onSurface).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 56)
        }
        .buttonStyle(.npRow)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pal.name): \(line)")
        .accessibilityHint("Opens \(pal.name)")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - One line

/// A section in one line (size S).
struct LineButton: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let symbol: String
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 12))
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(theme.onSurfaceVariant).frame(width: 24).accessibilityHidden(true)
                row {
                    Text(title).font(theme.rowTitle).foregroundStyle(theme.onSurface).lineLimit(2)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(value).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.outline)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
        .buttonStyle(.npRow)
    }
}
