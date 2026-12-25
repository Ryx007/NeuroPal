import Foundation
import NPReading

// More for the offline fixtures: a book of eleven chapters with equations,
// marks in the documents, and what the study tools answer.
public extension MockFixtures {
    /// About 17 000 words, the same on every launch.
    static let longText: DocumentText = {
        let chapters: [(title: String, opening: String)] = [
            ("1 Why two photons are more than twice one",
             "Two photons that were born together share a history. Measure one, and you learn something about the other that no wave could have told you. This book is about what can be done with that."),
            ("2 The state of a single mode",
             "A mode of the field behaves like a pendulum that can only take whole steps. Its energies are $E_n = \\hbar\\omega\\left(n + \\frac{1}{2}\\right)$, and the operator $\\hat{a}^{\\dagger}$ climbs the ladder by one rung: $\\hat{a}^{\\dagger}|n\\rangle = \\sqrt{n+1}\\,|n+1\\rangle$."),
            ("3 Coherent light and its noise",
             "A laser far above threshold is as close to a classical wave as light can come. Counting its photons still gives a spread, $\\Delta n = \\sqrt{\\bar{n}}$, because each one arrives without knowing about the last."),
            ("4 Correlation functions",
             "Everything a pair of detectors can say about light is in its correlation functions. The one that matters most here is"),
            ("5 Making pairs in a crystal",
             "Shine a strong violet beam through a crystal without a centre of symmetry, and now and then one photon leaves as two. Energy is kept, $\\omega_p = \\omega_s + \\omega_i$, and so is momentum, $\\mathbf{k}_p = \\mathbf{k}_s + \\mathbf{k}_i$."),
            ("6 Phase matching without tears",
             "The crystal is long, and pairs made at its front must not cancel those made at its back. That one demand decides the angles, the colours and most of the money in the laboratory."),
            ("7 Interference of two photons",
             "Send one photon into each side of a half-silvered mirror at the same moment, and they always leave together. No classical wave does this, and nothing has to touch."),
            ("8 Detectors, honestly",
             "A detector that clicks is an avalanche with a clock. It misses some photons, invents others, and is blind for a while after each. All three can be measured, and none of them can be wished away."),
            ("9 Images from coincidences",
             "Neither detector sees the picture. It appears only when their clicks are compared, one pair at a time, and it stays sharp where an ordinary lens would have given up."),
            ("10 Refocusing after the fact",
             "Because each pair carries a position and a direction, the plane of focus can be chosen when the measurement is over. What has been lost is time, not detail."),
            ("11 What to build next",
             "Faster arrays, brighter sources and patient software: each of them is being worked on somewhere as you read this. The last chapter is a list of open jobs."),
        ]
        let pool = [
            "The first thing to check is the alignment, because everything after it assumes the two beams meet.",
            "A narrow filter in front of the detector keeps the room out and lets the signal in.",
            "In practice the count rate is a few thousand pairs per second, which is enough for an image in a few minutes.",
            "The width of the peak says how well the arrival times are known, and nothing about the light itself.",
            "It helps to write down what is conserved before writing down anything else.",
            "Most of the background comes from pairs in which one photon was lost on the way.",
            "Change one thing at a time, and write the change into the notebook before looking at the result.",
            "The two paths can differ by a few micrometres before the dip begins to fill in.",
            "This is the point at which many people reach for a computer, but a sketch on paper is quicker.",
            "If the curve is flat, the photons can be told apart, and there is nothing left to interfere.",
            "The same argument holds for polarisation, with the angle of a wave plate in place of the delay.",
            "A longer crystal makes more pairs in a narrower band; a shorter one makes fewer, with more colours.",
            "What the detector calls a click is the end of a chain in which every link has its own delay.",
            "Nothing in this result depends on how far apart the two detectors stand.",
            "The average over many frames is what makes the picture appear, and it cannot be hurried.",
            "When the pump is weak, two pairs at once are rare enough to be forgotten.",
            "Read the last equation from right to left, and it becomes a recipe for the experiment.",
            "The number to remember is the ratio between coincidences and accidentals, not the rate of either.",
            "A classical wave can come close to this value, and the gap that is left is the whole point.",
            "Leave the laser on for an hour before trusting any drift of less than a degree.",
            "Twice the distance means a quarter of the light, but the correlation keeps its shape.",
            "The proof takes one line once the right basis has been chosen, and three pages otherwise.",
            "There is a simple test: block one arm, and see whether the pattern in the other changes.",
            "It does not, and that is why the pattern cannot be used to send a message.",
        ]
        var seed: UInt64 = 41
        func next(_ n: Int) -> Int {
            seed = (seed &* 6_364_136_223_846_793_005) &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(n))
        }
        var paragraphs = ["Light in Pairs: A Working Introduction"]
        var toc: [TocEntry] = []
        var pages = [PageAnchor(page: 1, startParagraph: 0)]
        var words = 0
        func add(_ p: String) {
            paragraphs.append(p)
            words += p.split(separator: " ").count
            if words / 260 + 1 > pages[pages.count - 1].page { pages.append(PageAnchor(page: words / 260 + 1, startParagraph: paragraphs.count)) }
        }
        for (i, c) in chapters.enumerated() {
            toc.append(TocEntry(title: c.title, order: i, startParagraph: paragraphs.count, startPage: words / 260 + 1))
            add(c.title)
            add(c.opening)
            if i == 3 {
                add("$$g^{(2)}(\\tau) = \\frac{\\langle \\hat{a}^{\\dagger}(t)\\,\\hat{a}^{\\dagger}(t+\\tau)\\,\\hat{a}(t+\\tau)\\,\\hat{a}(t) \\rangle}{\\langle \\hat{a}^{\\dagger}\\hat{a} \\rangle^2}$$")
                add("where $\\tau$ is the time between the two clicks. For $\\tau = 0$ it is 2 for thermal light, 1 for a laser, and 0 for a single atom, a value no classical field can reach.")
            }
            for k in 0..<18 {
                add((0..<(3 + next(4))).map { _ in pool[next(pool.count)] }.joined(separator: " "))
                if k == 8 { add("$$|\\psi\\rangle = \\frac{1}{\\sqrt{2}}\\left(|H\\rangle_s|V\\rangle_i + e^{i\\phi}|V\\rangle_s|H\\rangle_i\\right)$$") }
            }
        }
        return DocumentText(id: longID, title: "Light in Pairs: A Working Introduction", text: paragraphs.joined(separator: "\n\n"),
                            pageCount: pages[pages.count - 1].page, wordCount: words, toc: toc, pageMap: pages, source: "chunks")
    }()

    private static func mark(_ n: Int, _ kind: String, _ start: Int, _ end: Int, _ color: String?, _ excerpt: String, _ note: String = "", page: String) -> ReadingAnnotation {
        ReadingAnnotation(id: "mock-mark-\(n)", kind: kind, wordStart: Double(start), wordEnd: Double(end), color: color, excerpt: excerpt, note: note, page: page,
                          createdAt: "2026-12-20T09:0\(n % 10):00.000Z")!
    }

    /// Bookmarks, highlights and notes already in the documents.
    static let marks: [String: [ReadingAnnotation]] = {
        /// A mark on these words of a text document; a bookmark without a colour.
        func on(_ id: String, _ n: Int, _ phrase: String, _ color: String?, _ note: String = "") -> ReadingAnnotation? {
            guard let t = texts[id] else { return nil }
            let doc = TextDocument(text: t.text, pageMap: t.pageMap.map { .init(page: $0.page, startParagraph: $0.startParagraph) })
            let hit = ReadingText.search(ReadingText.searchIndex(doc.words), for: ReadingText.searchQuery(phrase), limit: 1).first
            let page = hit.flatMap { h in doc.anchors.last { $0.position <= h.start } }?.page ?? 1
            return hit.map { mark(n, color == nil ? "bookmark" : "highlight", $0.start, $0.end, color, doc.words[$0.start...$0.end].joined(separator: " "), note, page: String(page)) }
        }
        return [
            paperID: [
                on(paperID, 1, "recovers both from the correlation of their intensity fluctuations", "yellow"),
                on(paperID, 2, "each coincidence carries both a position and a direction", "blue", "The key idea. Compare with chapter 9 of Light in Pairs."),
                on(paperID, 3, "the depth of field is six times larger", "green"),
                on(paperID, 4, "Each point of the lens and each point of the object", nil),
            ].compactMap { $0 },
            longID: [
                on(longID, 5, "Everything a pair of detectors can say about light", "pink", "Look up the third-order one."),
                on(longID, 6, "The crystal is long", "yellow"),
                on(longID, 7, "A laser far above threshold is as close to a classical wave", nil),
            ].compactMap { $0 },
        ]
    }()

    static let recap = Recap(
        where: "You stopped where the paper explains why two detectors are needed.",
        points: ["An ordinary light-field camera pays for refocusing with resolution.", "Here one detector looks at the object and the other at the lens.",
                 "The picture appears only in the correlation between the two."],
        terms: [.init(term: "CPI", meaning: "correlation plenoptic imaging, the method of this paper"),
                .init(term: "Coincidence", meaning: "two clicks at the same moment, from one pair")])

    static let cards: [StudyDeck.Card] = [
        .init(front: "What does a plenoptic camera record besides intensity?", back: "The **direction** each ray came from, so the focus can be chosen later."),
        .init(front: "What is the price of a microlens array?", back: "Resolution: the pixels are shared between position and direction."),
        .init(front: "Where does the image appear in CPI?", back: "Only in the correlation between the two detectors, $\\Gamma(\\rho_1, \\rho_2)$."),
        .init(front: "Why is the acquisition slow?", back: "Only coincidences count."),
    ]

    static func study(_ request: StudyRequest, documentID: String) -> QueryAnswer {
        let sources = [Citation(chunkId: "mock-c2", page: 3, sectionHeading: "2 Setup", excerpt: "each coincidence carries both a position and a direction"),
                       Citation(chunkId: "mock-c3", page: 4, sectionHeading: "3 Refocusing", excerpt: "The refocused image keeps the full resolution of the object detector")]
        let text: String
        switch request {
        case .summary:
            text = """
            ## In short
            The paper shows how to choose the focus of a picture **after** taking it, without giving up detail [1].

            ## How it works
            - Photon pairs are split between two detectors.
            - One detector sees the object, the other sees the lens.
            - The picture is in $\\Gamma(\\rho_1, \\rho_2)$, the correlation between them.

            ## Why it matters
            The depth of field grows six times, and the resolution stays [2].
            """
        case .quiz:
            text = """
            1. **[easy]** What does each of the two detectors look at?
            **Answer:** One looks at the object, the other at the lens.

            2. **[medium]** Why is the resolution not reduced, as it is with a microlens array?
            **Answer:** No sensor is divided: position and direction are measured on two different detectors.

            3. **[hard]** What sets the time a measurement takes?
            **Answer:** Only coincidences contribute, so the pair rate and the speed of the detectors.
            """
        case .cheatsheet:
            text = """
            ## Key quantity
            $$\\Gamma(\\rho_1, \\rho_2) = \\langle \\Delta I_1(\\rho_1)\\, \\Delta I_2(\\rho_2) \\rangle$$

            | Quantity | Value |
            |---|---|
            | Pump | 405 nm |
            | Lines resolved | 50 μm |
            | Depth of field | 6 × |

            ## Pitfalls
            - Chaotic light works too, with a **lower contrast**.
            """
        case .explain:
            text = "Each pair is born in one place at one time. Finding one photon on the object's detector and its twin on the lens's detector fixes **two points of the same ray** [1]. Two points make a direction."
        }
        return QueryAnswer(answer: text, citations: sources, mode: "rag", model: "mock", provider: "mock")
    }
}
