import NPCore
import NPDay
import NPDayViews
import NPTheme
import NPTokens
import SwiftUI

/// Pal, the assistant: his face beside what he says, his five tools as one
/// row of words, and the open one below. All but Talk work without a
/// connection. A sheet from anywhere, and a page of its own (the Pal tab).
public struct PalAssistantView: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isPresented) private var isPresented
    @Environment(DayStore.self) private var day
    @Environment(AppNavigator.self) private var nav

    private let initialTool: PalTool?
    @State private var tool: PalTool = .whatNow
    @State private var started = false
    @State private var breakdown = BreakdownModel()
    @State private var talk = TalkModel()
    @State private var undo = NPUndo()
    @State private var now = Date()

    public init(initialTool: PalTool? = nil) { self.initialTool = initialTool }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // The tools stay in reach while a long list scrolls. A talk needs
                // the room, and so does very large text: there they scroll too.
                LazyVStack(alignment: .leading, spacing: 0,
                           pinnedViews: tool == .talk || typeSize.isAccessibilitySize ? [] : [.sectionHeaders]) {
                    // A header that stays in reach is drawn last, and VoiceOver would
                    // come to it last: his words, the tools, then the open one.
                    speaking.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 8)
                        .accessibilityElement(children: .contain)
                        .accessibilitySortPriority(2)
                    Section {
                        panel
                            .padding(.horizontal, 20)
                            .padding(.top, 20)
                            .padding(.bottom, 32)
                            .frame(maxWidth: 680, alignment: .leading)
                    } header: {
                        ToolRow(tool: $tool).background(theme.surface).accessibilitySortPriority(1)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: talk.sending) { _, _ in showLatest(proxy) }
            .onChange(of: day.chat.count) { _, _ in showLatest(proxy) }
            .onChange(of: tool, initial: true) { _, t in if t == .talk, !day.chat.isEmpty { showLatest(proxy) } }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if tool == .talk { TalkField(model: talk) } }
        .background(NPBackground())
        .overlay(alignment: .bottom) { NPUndoBar(undo) }
        .environment(\.npQuiet, day.day.currentCheckIn(now: now)?.state == .red)
        .onAppear(perform: start)
        .onChange(of: initialTool) { _, t in if let t { tool = t } }
        .onChange(of: theme.appearance.pal) { _, p in day.pal = p }
        .task { while (try? await Task.sleep(for: .seconds(30))) != nil { now = Date() } }
    }

    // MARK: Pal

    /// His face and his words. While someone is overwhelmed he only says that
    /// he is there; otherwise the words go with the open tool.
    private var speaking: some View {
        let pal = theme.appearance.pal
        let state = day.day.currentCheckIn(now: now)?.state
        let line = says(pal, state)
        return HStack(spacing: 16) {
            PalAvatar(pal: pal, palette: theme.palette, mood: PalMood(state), size: 56, motion: theme.motionLevel)
            Text(line).font(theme.bodyFont).foregroundStyle(theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("\(pal.name): \(line)")
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if isPresented {
                Button { nav.palOpen = false } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(.npRow)
                .accessibilityLabel("Close")
                .keyboardShortcut(.cancelAction)
            }
        }
    }

    private func says(_ pal: Appearance.Pal, _ state: NervousState?) -> String {
        if state == .red { return PalLogic.hello(pal, state: .red) }
        switch tool {
        case .whatNow: return state == .green ? Tokens.palSay(pal, "now") : PalLogic.hello(pal, state: state)
        case .breakdown: return Tokens.palSay(pal, "breakdown")
        case .dump: return Tokens.palSay(pal, "dump")
        case .talk: return Tokens.palSay(pal, "talk")
        case .sit:
            guard let sit = day.day.sit else { return Tokens.palSay(pal, "sit") }
            return Tokens.palSay(pal, !sit.isRunning ? "sitEnd" : sit.checkIn == .asked ? "sitCheck" : "sitStart")
        }
    }

    // MARK: The open tool

    @ViewBuilder private var panel: some View {
        switch tool {
        case .whatNow: WhatNowPanel(now: now) { tool = $0 }
        case .breakdown: BreakdownPanel(model: breakdown) { tool = .sit }
        case .dump: DumpPanel(undo: undo)
        case .sit: SitPanel()
        case .talk: TalkPanel(model: talk)
        }
    }

    private func showLatest(_ proxy: ScrollViewProxy) {
        guard tool == .talk else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(theme.answer) {
                // A careful answer from its top: his words and the calming
                // steps come first, not the end of the list of numbers.
                if let last = day.chat.last, last.crisis { proxy.scrollTo(last.id, anchor: .top) } else { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    private func start() {
        day.pal = theme.appearance.pal
        now = Date()
        guard !started else { return }
        started = true
        tool = initialTool ?? (day.day.sit != nil ? .sit : .whatNow)
        // Mock screenshots only: -NPPalTask "…" breaks a task down, -NPPalSay "…" says something.
        guard !day.isPersistent else { return }
        if let task = DebugLaunch.string("NPPalTask"), !task.isEmpty { (breakdown.task, tool) = (task, .breakdown) }
        if let text = DebugLaunch.string("NPPalSay"), !text.isEmpty { (day.chatDraft, talk.sendsAtOnce, tool) = (text, true, .talk) }
    }
}

/// The five tools: words in a row that scrolls sideways where it must, and
/// wraps with very large text.
private struct ToolRow: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(DayStore.self) private var day
    @Binding var tool: PalTool

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                NPFlowLayout(spacing: 8, lineSpacing: 8) { words }.padding(.horizontal, 20)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) { words }.padding(.horizontal, 12)
                    }
                    .onChange(of: tool, initial: true) { _, t in withAnimation(theme.answer) { proxy.scrollTo(t, anchor: .center) } }
                }
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(theme.appearance.pal.name)’s tools")
    }

    private var words: some View {
        ForEach(PalTool.allCases, id: \.self) { t in
            let on = tool == t
            Button { tool = t } label: {
                Text(t.title)
                    .font(theme.font(on ? .bodySemi : .bodyMedium, size: 15, relativeTo: .callout))
                    .foregroundStyle(on ? theme.selectedInk : theme.onSurface)
                    .fixedSize()
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(theme.controlShape.fill(on ? theme.selected : Color.clear))
            }
            .buttonStyle(.npRow)
            .id(t)
            .accessibilityLabel(t == .sit && day.day.sit?.isRunning == true ? "\(t.title), running" : t.title)
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        }
    }
}

#Preview("Pal, Classic") { PalPreview(theme: .classic) { PalAssistantView(initialTool: .whatNow) } }

#Preview("Pal, Signal, Talk") { PalPreview(theme: .signal) { PalAssistantView(initialTool: .talk) } }

/// The environment Pal's previews need, all in memory.
struct PalPreview<Content: View>: View {
    let theme: NPTheme
    @ViewBuilder var content: Content
    @State private var session = AppSession(
        store: MemorySessionStore(StoredSession(host: "https://mock.neuropal.invalid", token: "mock-token", user: MockFixtures.user)),
        makeAPI: { host in MockNeuroPalAPI(host: host, latency: .zero) })
    @State private var nav = AppNavigator()
    @State private var day = DayStore(persist: false)
    @State private var prefs = AppPreferences(defaults: nil)

    var body: some View {
        content.environment(session).environment(nav).environment(day).environment(prefs).npTheme(theme)
    }
}
