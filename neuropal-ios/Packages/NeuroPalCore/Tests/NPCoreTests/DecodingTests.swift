import Foundation
import NPReading
import Testing
@testable import NPCore

// Replies shaped exactly as neuropal-backend/src/routes sends them, through
// the real client (so the envelope handling is tested too).
@Suite("Server JSON")
struct DecodingTests {
    @Test func signInReply() async throws {
        let server = StubServer(always: .json(200, Wire.auth(token: "jwt.a.b")))
        let result = try await server.api().login(email: "ryx@example.com", password: "x")
        #expect(result.token == "jwt.a.b")
        #expect(result.user.id == "64f0c0ffee00000000000aa1")
        #expect(result.user.name == "Ryx")
        #expect(result.user.timezone == "Europe/Rome")
        #expect(result.user.appearance == nil)
    }

    @Test func meWithAndWithoutARefresh() async throws {
        let plain = try await StubServer(always: .json(200, Wire.me())).api(token: "t").me()
        #expect(plain.user.email == "ryx@example.com")
        #expect(plain.refreshedToken == nil)
        let refreshed = try await StubServer(always: .json(200, Wire.me(refreshedToken: "fresh"))).api(token: "t").me()
        #expect(refreshed.refreshedToken == "fresh")
        #expect(refreshed.user.id == "64f0c0ffee00000000000aa1")
    }

    @Test func authConfigAndItsDefaults() async throws {
        let invite = try await StubServer(always: .json(200, #"{"localMode":false,"signup":"invite"}"#)).api().authConfig()
        #expect(invite == AuthConfig(localMode: false, signup: "invite"))
        #expect(invite.needsInvite && invite.signupOpen)
        let local = try await StubServer(always: .json(200, #"{"localMode":true,"signup":"closed"}"#)).api().authConfig()
        #expect(local.localMode)
        #expect(!local.signupOpen)
        let odd = try await StubServer(always: .json(200, #"{"signup":"maybe"}"#)).api().authConfig()
        #expect(odd == AuthConfig(localMode: false, signup: "invite"))
    }

    @Test func documentList() async throws {
        let list = "[\(Wire.document),{\"_id\":\"64f0c0ffee00000000000002\",\"title\":\"Book\",\"type\":\"epub\",\"status\":\"embedding\",\"progress\":0.37,\"createdAt\":\"2026-10-28T10:00:00Z\",\"readingProgress\":0,\"lastReadAt\":null}]"
        let docs = try await StubServer(always: .json(200, list)).api(token: "t").documents(query: nil)
        #expect(docs.count == 2)
        #expect(docs[0].id == "64f0c0ffee00000000000001")
        #expect(docs[0].subtitle == "D'Angelo et al.")
        #expect(docs[0].readingProgress == 0.4)
        #expect(docs[0].lastReadAt != nil)
        #expect(docs[0].pageCount == 12)
        #expect(docs[1].type == .epub)
        #expect(docs[1].status == .embedding)
        #expect(docs[1].status.isProcessing)
        #expect(docs[1].progress == 0.37)
        #expect(docs[1].lastReadAt == nil)
    }

    @Test func documentText() async throws {
        let json = #"""
        {"id":"64f0c0ffee00000000000001","title":"CPI","text":"One.\n\nTwo.\n\nThree.","pageCount":3,"wordCount":3,
         "toc":[{"title":"Intro","order":0,"startParagraph":0,"startPage":1}],"pageMap":[{"page":1,"startParagraph":0},{"page":2,"startParagraph":2}],
         "source":"chunks"}
        """#
        let text = try await StubServer(always: .json(200, json)).api(token: "t").documentText(id: "64f0c0ffee00000000000001")
        #expect(text.text.components(separatedBy: "\n\n").count == 3)
        #expect(text.toc.first?.title == "Intro")
        #expect(text.pageMap.last == PageAnchor(page: 2, startParagraph: 2))
        #expect(text.source == "chunks")
        // A raw-file answer has no toc or pageMap at all.
        let raw = try await StubServer(always: .json(200, #"{"id":"x","title":"t","text":"hi","source":"raw-file"}"#))
            .api(token: "t").documentText(id: "x")
        #expect(raw.toc.isEmpty && raw.pageMap.isEmpty)
    }

    @Test func progressTicketAndManifest() async throws {
        let progress = try await StubServer(always: .json(200, #"{"documentId":"d","progress":0.25,"lastWordIndex":512,"lastPage":null,"lastOpenedAt":"2026-10-29T08:00:00.123Z"}"#))
            .api(token: "t").readingProgress(id: "d")
        #expect(progress.progress == 0.25)
        #expect(progress.lastWordIndex == 512)
        #expect(progress.lastPage == nil)
        #expect(progress.lastOpenedAt != nil)

        let ticket = try await StubServer(always: .json(200, #"{"ticket":"eyJ.a.b","expiresAt":"2026-10-29T20:00:00.000Z"}"#))
            .api(token: "t").ticket(documentID: "d")
        #expect(ticket.ticket == "eyJ.a.b")
        #expect(ticket.expiresAt != nil)
        let local = try await StubServer(always: .json(200, #"{"ticket":null,"expiresAt":null}"#)).api().ticket(documentID: "d")
        #expect(local.ticket == nil)

        let manifest = try await StubServer(always: .json(200, #"""
        {"id":"d","title":"Book","spine":[{"index":0,"href":"OEBPS/ch1.xhtml","words":400},{"index":1,"href":"OEBPS/ch2.xhtml","words":90}],
         "toc":[{"title":"Part I","href":null,"anchor":null,"chapter":null,"word":0,"children":[{"title":"1.1","href":"OEBPS/ch1.xhtml","anchor":"s1","chapter":0,"word":120,"children":[]}]}],
         "pageList":[{"page":"xii","href":"OEBPS/ch1.xhtml","anchor":"p12","chapter":0,"word":7},{"page":3,"href":"OEBPS/ch2.xhtml","chapter":1,"word":0}],
         "totalWords":490,"cover":null,"meta":{"title":"Book","authors":["A"],"language":"it"}}
        """#)).api(token: "t").epubManifest(documentID: "d")
        #expect(manifest.spine.map(\.words) == [400, 90])
        #expect(manifest.pageList.map(\.page) == ["xii", "3"])
        #expect(manifest.meta.language == "it")
        #expect(manifest.book.contents.map(\.title) == ["Part I", "1.1"])
        #expect(manifest.book.contents[0].position == 120)
        #expect(manifest.book.pages.last == "3")
        // As it is kept on the device.
        #expect(try JSONDecoder.neuropal.decode(EpubManifest.self, from: JSONEncoder.neuropal.encode(manifest)) == manifest)
    }

    @Test func thePlaceOfAnotherDevice() async throws {
        let epub = ReadingProgress(progress: 0.4, lastWordIndex: 12, lastPage: 3, lastOpenedAt: Date(timeIntervalSince1970: 1_798_113_700),
                                   positionAt: Date(timeIntervalSince1970: 1_798_113_600.001))
        #expect(epub.place(isEpub: true) == ReadingPlace(position: 3_000_012, at: "2026-12-24T12:00:00.001Z"))
        #expect(ReadingProgress(progress: 0, lastWordIndex: 0).place(isEpub: false) == nil)
    }

    @Test func marksStudyAndRecap() async throws {
        let marks = try await StubServer(always: .json(200, #"""
        {"items":[{"id":"a","kind":"highlight","wordStart":4,"wordEnd":9,"color":"#A8D5FF","excerpt":"x","note":"","page":3,"createdAt":"2026-12-24T12:00:00.000Z","updatedAt":"2026-12-24T12:00:00.000Z","deletedAt":null},{"id":"bad"}],"now":"2026-12-24T12:00:01.000Z"}
        """#)).api(token: "t").syncAnnotations(documentID: "d", [])
        #expect(marks.map(\.id) == ["a"] && marks[0].color == .blue && marks[0].page == "3")
        let recap = try await StubServer(always: .json(200, #"{"where":"Here.","points":["One"],"terms":[{"term":"CPI","meaning":"m"}]}"#))
            .api(token: "t").recap(documentID: "d", chapter: 2, word: 40)
        #expect(recap == Recap(where: "Here.", points: ["One"], terms: [.init(term: "CPI", meaning: "m")]))
        let server = StubServer(always: .json(200, #"{"answer":"A","citations":[]}"#))
        _ = try await server.api(token: "t").study(documentID: "d", .quiz(count: 5, .hard))
        #expect(server.last?.path == "/api/documents/d/quiz" && server.last?.json()?["count"] as? Int == 5 && server.last?.json()?["difficulty"] as? String == "hard")
        _ = try await server.api(token: "t").study(documentID: "d", .explain(passage: String(repeating: "x", count: 3000), .quick))
        #expect((server.last?.json()?["passage"] as? String)?.count == 2000)
    }

    @Test func groundedAnswerAndChat() async throws {
        let answer = try await StubServer(always: .json(200, #"""
        {"answer":"It correlates two detectors.","citations":[{"chunkId":"64f0c0ffee000000000000c1","page":3,"sectionHeading":"Method","excerpt":"two detectors"},{"excerpt":"no chunk"}],
         "verbatim":["two detectors","no chunk"],"threadId":"d:2026-10-29","mode":"rag","method":"rag","model":"gemini-2.5-flash","provider":"gemini","chunksUsed":8}
        """#)).api(token: "t").ask(documentID: "d", question: "How?", threadID: nil)
        #expect(answer.citations.count == 2)
        #expect(answer.citations[0].page == 3)
        #expect(answer.citations[1].chunkId == nil)
        #expect(answer.threadId == "d:2026-10-29")
        #expect(answer.mode == "rag")
        #expect(answer.chunksUsed == 8)

        let chat = try await StubServer(always: .json(200, #"""
        [{"_id":"m1","userId":"u","documentId":"d","threadId":"d:2026-10-29","role":"user","content":"How?","citations":[],"createdAt":"2026-10-29T09:00:00.000Z","__v":0},
         {"_id":"m2","role":"assistant","content":"It correlates.","citations":[{"chunkId":"c1","page":null,"excerpt":"x","_id":"z"}],"model":"m","tokens":{"total":10},"createdAt":"2026-10-29T09:00:03.000Z"}]
        """#)).api(token: "t").chat(documentID: "d", threadID: nil)
        #expect(chat.map(\.role) == [.user, .assistant])
        #expect(chat[1].citations.first?.chunkId == "c1")
        #expect(chat[1].citations.first?.page == nil)
    }

    @Test func pal() async throws {
        let steps = try await StubServer(always: .json(200, #"{"steps":["Open the file","Read the first line","Stop for water"],"provider":"gemini","model":"g"}"#))
            .api(token: "t").palBreakdown(task: "Read")
        #expect(steps.steps.count == 3)
        #expect(!steps.crisis)
        #expect(steps.reply == nil)
        // A crisis-sounding task never reaches the model: the careful reply, no steps.
        let careful = try await StubServer(always: .json(200, #"{"steps":[],"crisis":true,"reply":"I’m really glad you told me."}"#))
            .api(token: "t").palBreakdown(task: "x")
        #expect(careful.crisis)
        #expect(careful.steps.isEmpty)
        #expect(careful.reply == "I’m really glad you told me.")
        let bare = try await StubServer(always: .json(200, #"{"crisis":true,"reply":"Call someone you trust."}"#))
            .api(token: "t").palBreakdown(task: "x")
        #expect(bare.crisis && bare.steps.isEmpty)
        // Without steps and without the flag it's not a breakdown.
        await #expect(throws: APIError.decoding("PalBreakdown")) {
            _ = try await StubServer(always: .json(200, #"{"reply":"?"}"#)).api(token: "t").palBreakdown(task: "x")
        }
        #expect(PalBreakdown(steps: ["a"]).crisis == false)
        let crisis = try await StubServer(always: .json(200, #"{"reply":"I’m really glad you told me.","crisis":true}"#))
            .api(token: "t").palChat(message: "x", context: nil)
        #expect(crisis.crisis)
        #expect(crisis.provider == nil)
        let plain = try await StubServer(always: .json(200, #"{"reply":"Okay."}"#)).api(token: "t").palChat(message: "x", context: nil)
        #expect(!plain.crisis)
    }
}
