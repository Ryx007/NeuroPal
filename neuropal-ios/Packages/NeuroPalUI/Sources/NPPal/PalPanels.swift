import NPCore
import NPDay
import NPDayViews
import NPTheme
import SwiftUI

func announce(_ text: String) {
    AccessibilityNotification.Announcement(text).post()
}

// MARK: - What now?

/// One next step for this moment. Without a check-in he asks for it below,
/// and the step follows the answer.
struct WhatNowPanel: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(AppSession.self) private var session
    @Environment(AppPreferences.self) private var prefs
    let now: Date
    let open: (PalTool) -> Void

    @State private var reading: PalLogic.ReadingItem?
    @State private var asks = false

    var body: some View {
        let current = day.day.currentCheckIn(now: now)
        VStack(alignment: .leading, spacing: 32) {
            SuggestionPanel(now: now, reading: reading, open: open)
            if asks {
                NPSection("How are you right now?") { CheckInControl(current: current) }
            }
            if current?.state == .red {
                Text("Nothing else is needed from you right now.").font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // The question stays once it was asked: it doesn't vanish under the finger.
        .onAppear { asks = current == nil }
        .task(id: session.phase) {
            reading = await ReadingLookup.current(api: session.isSignedIn ? session.api : nil, useSnapshot: day.isPersistent,
                                                  wordsPerMinute: prefs.wordsPerMinute)
        }
    }
}

// MARK: - Break it down

/// Kept by the assistant view, so another tool in between doesn't lose the
/// steps. Safety first, and offline: a task that sounds like a crisis is never
/// sent and never becomes steps, server or no server.
@MainActor
@Observable
final class BreakdownModel {
    var task = ""
    private(set) var loading = false
    private(set) var slow = false
    private(set) var outcome: PalLogic.BreakdownOutcome?
    var ticked: Set<Int> = []
    var added: Set<Int> = []
    @ObservationIgnored private var request = 0

    static let slowLine = "Still thinking. Quick steps are ready if you’d rather not wait."

    func run(api: any NeuroPalAPI) async {
        guard !loading else { return }
        switch PalLogic.outgoing(task, max: PalLogic.taskMaxChars) {
        case .nothing: return
        case .crisis:
            // Answered here, at once: nothing is sent.
            request += 1
            show(.crisis(reply: PalLogic.crisisReply))
            return
        case .send: break
        }
        request += 1
        let token = request
        let draft = task
        (loading, slow, outcome) = (true, false, nil)
        announce("Making the steps…")
        let timer = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(6))) != nil, let self, self.request == token, self.loading else { return }
            self.slow = true
            announce(Self.slowLine)
        }
        // The check runs again inside, and the server's own crisis answer
        // (`crisis: true`) comes back as `.crisis` too.
        let result = await PalLogic.breakdown(task: draft) { try await api.palBreakdown(task: $0) }
        timer.cancel()
        guard request == token else { return } // "Use quick steps" won meanwhile
        (loading, slow) = (false, false)
        if let result { show(result) }
    }

    /// Without waiting for the server (still checked for a crisis first).
    func quick() {
        request += 1
        (loading, slow) = (false, false)
        show(PalLogic.quickBreakdown(task: task))
    }

    private func show(_ result: PalLogic.BreakdownOutcome) {
        (outcome, ticked, added) = (result, [], [])
        switch result {
        case .crisis(let reply): announce(reply)
        case .steps(let steps, _): announce("\(steps.count) small steps")
        }
    }
}

/// A big task in, tiny steps out: from the server, or Pal's own (he says which).
struct BreakdownPanel: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(AppSession.self) private var session
    @Bindable var model: BreakdownModel
    let sit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Write the intro of my thesis", text: $model.task)
                .npField()
                .focused($focused)
                .submitLabel(.go)
                .onSubmit(run)
                .onChange(of: model.task) { _, t in
                    // The server counts UTF-16 units (an emoji is two).
                    if t.utf16.count > PalLogic.taskMaxChars { model.task = PalLogic.capUTF16(t, PalLogic.taskMaxChars) }
                }
                .accessibilityLabel("The task")
            Button("Break it down", action: run)
                .buttonStyle(.npPrimary)
                .disabled(PalLogic.collapseWhitespace(model.task).isEmpty || model.loading)
            if model.loading {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(model.slow ? BreakdownModel.slowLine : "Making the steps…").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                if model.slow { Button("Use quick steps") { model.quick() }.buttonStyle(.npSecondary) }
            }
            switch model.outcome {
            case .crisis(let reply)?: CrisisAnswer(reply).padding(.top, 8)
            case .steps(let steps, let note)?: list(steps, note: note).padding(.top, 8)
            case nil: EmptyView()
            }
        }
        .onAppear {
            // Mock screenshots: a task given at launch runs by itself.
            if !day.isPersistent, model.outcome == nil { run() }
        }
    }

    private func run() {
        focused = false
        let api = session.api
        Task { await model.run(api: api) }
    }

    private func list(_ steps: [String], note: String?) -> some View {
        let done = model.ticked.count
        return NPSection("\(steps.count) small \(steps.count == 1 ? "step" : "steps")", note: done > 0 ? "\(done) of \(steps.count) done" : nil) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    row(i, step)
                    if i < steps.count - 1 { NPHairline() }
                }
                Group {
                    if let note { Text(note) }
                    if !day.day.canAddTask { Text("Your minimum day has five things already.") }
                }
                .font(theme.secondLine)
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                if let first = steps.first {
                    Button("Do the first step with me") {
                        day.startSit(minutes: 10, label: first)
                        sit()
                    }
                    .buttonStyle(.npSecondary)
                    .accessibilityHint("Starts 10 minutes with \(theme.appearance.pal.name)")
                    .padding(.top, 16)
                }
            }
        }
    }

    private func row(_ i: Int, _ step: String) -> some View {
        let done = model.ticked.contains(i)
        let added = model.added.contains(i)
        return HStack(spacing: 8) {
            Button {
                if done { model.ticked.remove(i) } else { model.ticked.insert(i) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 26))
                        .foregroundStyle(done ? theme.calm : theme.outline)
                        .frame(width: 48, height: 48)
                    Text(step).font(theme.bodyFont).foregroundStyle(done ? theme.onSurfaceVariant : theme.onSurface).strikethrough(done)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.leading, -11)
                .padding(.vertical, 4)
            }
            .buttonStyle(.npRow)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(i + 1): \(step)")
            .accessibilityValue(done ? "Done" : "Not done")
            .accessibilityAddTraits(.isToggle)
            Button {
                if day.addTask(step) {
                    model.added.insert(i)
                    announce("On your minimum day now.")
                }
            } label: {
                Image(systemName: added ? "checkmark" : "plus").font(.system(size: 18, weight: .medium))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 48, height: 48)
                    .opacity(added || day.day.canAddTask ? 1 : 0.4)
            }
            .buttonStyle(.npRow)
            .disabled(added || !day.day.canAddTask)
            .accessibilityLabel(added ? "Step \(i + 1) is on your minimum day" : "Add step \(i + 1) to your minimum day")
        }
    }
}

// MARK: - Brain dump

/// Thoughts out of the head; sort them later, or never. They stay on the
/// person's devices and are read by nobody: only a line that sounds like it is
/// about hurting themselves brings up the calming steps, right here.
struct DumpPanel: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(DayStore.self) private var day
    let undo: NPUndo
    @State private var draft = ""
    @State private var said: String?
    @State private var heavy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("A thought, a worry, a to-do", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .npField()
                    .focused($focused)
                    .submitLabel(.done)
                    // A field that grows takes Return as a new line; here Return means done.
                    .onChange(of: draft) { old, new in if new == old + "\n" { add() } }
                    .accessibilityLabel("New line for the brain dump")
                NPRoundButton("plus", label: "Save", filled: true, action: add)
                    .disabled(draft.allSatisfy(\.isWhitespace))
            }
            if let said { Text(said).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true) }
            if heavy { CalmLine() }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(day.day.dump) { item in
                    row(item)
                    if item.id != day.day.dump.last?.id { NPHairline() }
                }
            }
        }
    }

    private func row(_ item: DumpItem) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        let short = PalLogic.shorten(item.text, 40)
        return layout {
            Text(item.text).font(theme.bodyFont).foregroundStyle(theme.onSurface)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                icon("checklist", "Move “\(short)” to the minimum day") { move(item) }
                icon("trash", "Delete “\(short)”") {
                    guard let gone = day.removeDump(item.id) else { return }
                    undo.deleted("Deleted “\(PalLogic.shorten(gone.text, 28))”.") { day.restoreDump(gone) }
                }
            }
        }
        .frame(minHeight: 48)
    }

    private func icon(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(theme.onSurfaceVariant).frame(width: 48, height: 48)
        }
        .buttonStyle(.npRow)
        .accessibilityLabel(label)
    }

    private func add() {
        guard let saved = day.addDump(draft) else { return }
        draft = ""
        said = nil
        heavy = PalLogic.soundsLikeOwnCrisis(saved.text)
        announce(heavy ? "Saved. The calming steps and someone to call are below." : "Saved.")
        focused = !heavy
    }

    private func move(_ item: DumpItem) {
        switch day.moveDumpToTasks(item.id) {
        case .moved: said = "On your minimum day now."
        case .kept: said = "On your minimum day now. The whole note stays here."
        case .full: said = "Your minimum day has five things already."
        }
        announce(said ?? "")
    }
}
