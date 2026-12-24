import NPCore
import NPReading
import NPTheme
import SwiftUI

/// Study: a summary, a quiz, a cheat sheet, cards, or a passage explained,
/// all made from the open document.
struct StudyView: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession

    private var model: StudyModel { session.study }

    var body: some View {
        @Bindable var model = session.study
        VStack(spacing: 0) {
            PanelHead(title: "Study") { session.panel = nil }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(StudyModel.Tool.allCases) { t in
                        Button { model.tool = t } label: {
                            HStack(spacing: 6) {
                                Text(t.title)
                                if model.slot(t).isWorking { ProgressView().controlSize(.mini).tint(theme.chosenInk) }
                            }
                        }
                        .buttonStyle(ChoiceStyle(chosen: model.tool == t))
                        .accessibilityLabel(model.slot(t).isWorking ? "\(t.title), being made" : t.title)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.vertical, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if model.tool == .flashcards { DeckView(session: session) } else { TextTool(session: session, tool: model.tool) }
                }
                .frame(maxWidth: 700, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(20)
            }
        }
        .task { await model.loadDeck() }
    }
}

/// Summary, quiz, cheat sheet, explain: choices, one button, the result.
private struct TextTool: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    let tool: StudyModel.Tool

    var body: some View {
        @Bindable var model = session.study
        let slot = model.slot(tool)
        if tool == .explain {
            if let passage = model.passage {
                Text("“\(passage)”").font(theme.bodyFont).italic().foregroundStyle(theme.onSurfaceVariant).lineLimit(6).padding(.leading, 12)
                    .overlay(alignment: .leading) { theme.outlineVariant.frame(width: 2) }
            } else {
                EmptyNote(text: "Press and hold a word in the text, choose More, then Explain this.")
            }
        }
        if !slot.isWorking {
            switch tool {
            case .summary, .explain:
                if tool == .summary || model.passage != nil {
                    Choices(title: "How much", options: [(StudyRequest.Depth.quick, "Short"), (.intuitive, "In plain words"), (.comprehensive, "Thorough")], value: $model.depth)
                }
            case .quiz:
                Choices(title: "Questions", options: [(5, "5"), (10, "10"), (15, "15")], value: $model.questions)
                Choices(title: "Difficulty", options: [(StudyRequest.Difficulty.mixed, "Mixed"), (.easy, "Easy"), (.hard, "Hard")], value: $model.difficulty)
            case .cheatsheet, .flashcards: EmptyView()
            }
            if tool != .explain || model.passage != nil {
                if slot.result == nil {
                    Button(first) { model.make(tool, in: session) }.buttonStyle(.npPrimary)
                } else {
                    Button("Make another one") { model.make(tool, in: session) }.buttonStyle(WordButtonStyle())
                }
            }
        } else {
            WaitingLines(text: "Reading the document") { model.stop(tool) }
            Text("You can go on reading.").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
        }
        if let problem = slot.problem {
            Label(problem, systemImage: "exclamationmark.circle").font(theme.bodyFont).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
        }
        if let r = slot.result {
            if let quiz = r.quiz { QuizView(quiz: quiz, revealed: $model.revealed) } else { AnswerText(r.text) }
            HStack(alignment: .top, spacing: 0) {
                SourceList(citations: r.citations) { c in
                    if UIDevice.current.userInterfaceIdiom == .phone { session.panel = nil }
                    Task { await session.show(c) }
                }
                Spacer(minLength: 0)
                CopyButton(text: AnswerBlock.plain(r.text))
            }
        }
    }

    private var first: String {
        switch tool {
        case .summary: return "Make a summary"
        case .quiz: return "Make a quiz"
        case .cheatsheet: return "Make a cheat sheet"
        default: return "Explain"
        }
    }
}

/// Every answer stays hidden until it is asked for.
private struct QuizView: View {
    @Environment(\.npTheme) private var theme
    let quiz: StudyQuiz
    @Binding var revealed: Set<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !quiz.intro.isEmpty { AnswerText(quiz.intro) }
            ForEach(quiz.questions) { q in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(q.number).").font(theme.font(.bodySemi, size: 16, relativeTo: .body)).monospacedDigit().foregroundStyle(theme.onSurfaceVariant)
                        AnswerText(q.question)
                    }
                    if let level = q.level { Text(level.prefix(1).uppercased() + level.dropFirst()).font(theme.small).foregroundStyle(theme.onSurfaceVariant).padding(.leading, 26) }
                    if revealed.contains(q.id) { AnswerText(q.answer).padding(.leading, 26) }
                    Button(revealed.contains(q.id) ? "Hide the answer" : "Show the answer") {
                        if revealed.remove(q.id) == nil { revealed.insert(q.id) }
                    }
                    .buttonStyle(WordButtonStyle())
                    .padding(.leading, 26)
                }
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { theme.hairline.frame(height: 0.5) }
            }
        }
    }
}

/// Recall the answer, then "Again" (it comes back) or "Got it" (it is put away).
private struct DeckView: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession

    var body: some View {
        @Bindable var model = session.study
        let slot = model.slot(.flashcards)
        if let deck = model.deck {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(deck.recalled) of \(deck.cards.count) known").font(theme.secondLine).monospacedDigit().foregroundStyle(theme.onSurfaceVariant)
                ProgressView(value: Double(deck.recalled), total: Double(deck.cards.count)).tint(theme.accentText).accessibilityHidden(true)
                if let card = deck.current {
                    VStack(alignment: .leading, spacing: 16) {
                        AnswerText(card.front, size: 19)
                        if model.flipped {
                            theme.hairline.frame(height: 1)
                            AnswerText(card.back, size: 17)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
                    .padding(20)
                    .background(theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { model.flipped = true }
                    if model.flipped {
                        HStack(spacing: 12) {
                            Button("Again") { model.grade(gotIt: false) }.buttonStyle(.npSecondary).accessibilityHint("The card comes back later")
                            Button("Got it") { model.grade(gotIt: true) }.buttonStyle(.npPrimary).accessibilityHint("Puts the card away")
                        }
                    } else {
                        Button("Show the answer") { model.flipped = true }.buttonStyle(.npPrimary)
                    }
                } else {
                    Text("You know all \(deck.cards.count) cards.").font(theme.sectionTitle).foregroundStyle(theme.onSurface)
                    Button("Shuffle and start again") { model.shuffle() }.buttonStyle(.npPrimary)
                }
            }
        }
        if slot.isWorking {
            WaitingLines(text: "Writing your cards") { model.stop(.flashcards) }
        } else {
            Choices(title: model.deck == nil ? "Cards" : "Cards in a new deck", options: [(10, "10"), (15, "15"), (25, "25")], value: $model.cardCount)
            if model.deck == nil {
                Button("Make cards") { model.make(.flashcards, in: session) }.buttonStyle(.npPrimary)
            } else {
                Button("Make a new deck") { model.make(.flashcards, in: session) }.buttonStyle(WordButtonStyle())
            }
        }
        if let problem = slot.problem {
            Label(problem, systemImage: "exclamationmark.circle").font(theme.bodyFont).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
        }
    }
}
