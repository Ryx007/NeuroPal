import Foundation
import NPCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// For the app: `.backgroundTask(.urlSession(LibraryUploads.sessionID)) { await LibraryUploads.finishBackgroundEvents() }`
public enum LibraryUploads {
    public static let sessionID = "io.neuropal.ios.uploads"
    /// Uploads ended while the app was away: takes note of them.
    public static func finishBackgroundEvents() async { await UploadCenter.shared.finishEvents() }
}

/// Files on their way into the library. The system does the sending, so it
/// goes on while the phone is locked or the app is gone; what became of a
/// file is known when the app is back.
@MainActor
@Observable
final class UploadCenter {
    struct Upload: Identifiable, Equatable {
        enum State: Equatable {
            /// Copying it out of Files or iCloud.
            case preparing
            case sending(Double)
            case failed(String)
        }

        let id: String
        let name: String
        var state: State
    }

    private(set) static var existing: UploadCenter?

    static var shared: UploadCenter {
        if let existing { return existing }
        let center = UploadCenter()
        existing = center
        return center
    }

    /// Uploads of an earlier start of the app, if there were any.
    static func resume() { if UploadFiles.areThere { _ = shared } }

    /// Signed out: nothing of it goes on.
    static func forget() {
        if existing != nil || UploadFiles.areThere { shared.cancelAll() }
    }

    private(set) var uploads: [Upload] = []
    /// Counts the files that have arrived: the library asks for its list again.
    private(set) var arrived = 0
    /// What has to be sent again, by upload.
    @ObservationIgnored private var requests: [String: URLRequest] = [:]
    @ObservationIgnored private var sources: [String: URL] = [:]
    @ObservationIgnored private let transfers = Transfers()
    @ObservationIgnored private var session: URLSession!
    @ObservationIgnored private var eventsDone = false
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []

    private init() {
        let configuration = URLSessionConfiguration.background(withIdentifier: LibraryUploads.sessionID)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.timeoutIntervalForResource = 2 * 24 * 3600
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        session = URLSession(configuration: configuration, delegate: transfers, delegateQueue: .main)
        transfers.center = self
        session.getAllTasks { [weak self] tasks in
            let running = tasks.compactMap { t in Note(t).map { ($0, t.countOfBytesExpectedToSend > 0 ? Double(t.countOfBytesSent) / Double(t.countOfBytesExpectedToSend) : 0) } }
            Task { @MainActor in running.forEach { self?.sent($0.0, $0.1) } }
        }
    }

    // MARK: Adding

    /// - Parameter copied: the files are the app's own already (a drop).
    func add(_ files: [URL], copied: Bool, api: any NeuroPalAPI) {
        for file in files {
            let id = UUID().uuidString
            let kind = file.pathExtension.lowercased()
            guard UploadFiles.kinds.contains(kind) else {
                uploads.append(Upload(id: id, name: file.lastPathComponent,
                                      state: .failed("NeuroPal can’t read \(kind.isEmpty ? "this kind of" : ".\(kind)") files yet. PDF, EPUB, Word, PowerPoint, Markdown, text and DjVu work.")))
                continue
            }
            uploads.append(Upload(id: id, name: file.lastPathComponent, state: .preparing))
            Task { await prepare(id, file, copied: copied, api) }
        }
    }

    private func prepare(_ id: String, _ file: URL, copied: Bool, _ api: any NeuroPalAPI) async {
        do {
            let ready = try await Task.detached(priority: .userInitiated) { () -> URLRequest? in
                let own = copied ? file : try UploadFiles.copy(file)
                guard let parts = try api.uploadParts(fileURL: own, title: nil) else {
                    // (the fixtures: no server to send it to)
                    _ = try await api.upload(fileURL: own, title: nil)
                    UploadFiles.removeCopy(own)
                    return nil
                }
                UploadFiles.removeCopy(own)
                try UploadFiles.keep(parts.body, id)
                return parts.request
            }.value
            guard uploads.contains(where: { $0.id == id }) else { return UploadFiles.remove(id) }
            if let ready { start(id, ready) } else { finished(id) }
        } catch {
            sources[id] = file
            set(id, .failed(ReaderCopy.problem(error)))
        }
    }

    private func start(_ id: String, _ request: URLRequest) {
        guard let upload = uploads.first(where: { $0.id == id }) else { return }
        requests[id] = nil
        set(id, .sending(0))
        let task = session.uploadTask(with: request, fromFile: UploadFiles.body(id))
        task.taskDescription = Note(id: id, name: upload.name).text
        task.resume()
    }

    func tryAgain(_ id: String, _ api: any NeuroPalAPI) {
        if var request = requests[id] {
            // (the sign-in may be a new one since)
            if let token = api.token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            start(id, request)
        } else if let source = sources.removeValue(forKey: id) {
            set(id, .preparing)
            Task { await prepare(id, source, copied: false, api) }
        }
    }

    func canTryAgain(_ id: String) -> Bool { requests[id] != nil || sources[id] != nil }

    /// Stops it, or puts a failed one away.
    func cancel(_ id: String) {
        remove(id)
        session.getAllTasks { $0.first { Note($0)?.id == id }?.cancel() }
    }

    private func cancelAll() {
        uploads = []
        requests = [:]
        sources = [:]
        session.getAllTasks { $0.forEach { $0.cancel() } }
        ReaderStores.disk.async { UploadFiles.removeAll() }
    }

    private func set(_ id: String, _ state: Upload.State) {
        guard let i = uploads.firstIndex(where: { $0.id == id }), uploads[i].state != state else { return }
        uploads[i].state = state
    }

    private func remove(_ id: String) {
        uploads.removeAll { $0.id == id }
        requests[id] = nil
        sources[id] = nil
        let last = uploads.isEmpty
        ReaderStores.disk.async { last ? UploadFiles.removeAll() : UploadFiles.remove(id) }
    }

    private func finished(_ id: String) {
        remove(id)
        arrived += 1
    }

    // MARK: What the system says

    fileprivate func sent(_ note: Note, _ part: Double) {
        guard let i = uploads.firstIndex(where: { $0.id == note.id }) else {
            uploads.append(Upload(id: note.id, name: note.name, state: .sending(part)))
            return
        }
        // Whole percents: more would only draw the row again and again.
        if case .sending(let before) = uploads[i].state, Int(before * 100) == Int(part * 100) { return }
        uploads[i].state = .sending(part)
    }

    fileprivate func ended(_ note: Note, _ request: URLRequest?, status: Int?, answer: Data, error: (any Error)?) {
        if (error as? URLError)?.code == .cancelled { return }
        if let status, (200..<300).contains(status) {
            finished(note.id)
            return
        }
        struct Refusal: Decodable { let error: String? }
        let why: APIError = switch status {
        case nil: .offline
        case 401: .unauthorized
        case 429: .rateLimited(retryAfter: nil)
        case let status?: .server(status: status, message: (try? JSONDecoder().decode(Refusal.self, from: answer))?.error ?? "")
        }
        if !uploads.contains(where: { $0.id == note.id }) { uploads.append(Upload(id: note.id, name: note.name, state: .preparing)) }
        requests[note.id] = request
        set(note.id, .failed(ReaderCopy.problem(why)))
    }

    fileprivate func eventsAreDone() {
        eventsDone = waiting.isEmpty
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func finishEvents() async {
        guard !eventsDone else { return eventsDone = false }
        // (the system stops waiting for the app after half a minute)
        Task {
            try? await Task.sleep(for: .seconds(20))
            eventsAreDone()
        }
        await withCheckedContinuation { waiting.append($0) }
    }
}

/// What a transfer remembers over a restart of the app.
private struct Note: Codable {
    let id: String
    let name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init?(_ task: URLSessionTask) {
        guard let text = task.taskDescription, let note = try? JSONDecoder().decode(Note.self, from: Data(text.utf8)) else { return nil }
        self = note
    }

    var text: String? { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } }
}

/// The session speaks on the main queue.
private final class Transfers: NSObject, URLSessionDataDelegate {
    weak var center: UploadCenter?
    private var answers: [Int: Data] = [:]

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard let note = Note(task), totalBytesExpectedToSend > 0 else { return }
        MainActor.assumeIsolated { center?.sent(note, Double(totalBytesSent) / Double(totalBytesExpectedToSend)) }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        // (an answer is a few hundred bytes)
        if answers[dataTask.taskIdentifier, default: Data()].count < 1 << 20 { answers[dataTask.taskIdentifier, default: Data()].append(data) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let answer = answers.removeValue(forKey: task.taskIdentifier) ?? Data()
        guard let note = Note(task) else { return }
        let status = (task.response as? HTTPURLResponse)?.statusCode
        MainActor.assumeIsolated { center?.ended(note, task.originalRequest, status: status, answer: answer, error: error) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated { center?.eventsAreDone() }
    }
}

/// The files of uploads: the app's own copies, not in backups.
enum UploadFiles {
    static let kinds: Set<String> = ["pdf", "epub", "docx", "pptx", "md", "markdown", "txt", "djvu"]

    static let types: [UTType] = [.pdf, .epub, .plainText] + ["docx", "pptx", "md", "djvu"].compactMap { UTType(filenameExtension: $0) }

    private static let folder = URL.applicationSupportDirectory.appending(path: "NeuroPal Uploads", directoryHint: .isDirectory)

    static var areThere: Bool { FileManager.default.fileExists(atPath: folder.path) }
    static func body(_ id: String) -> URL { folder.appending(path: "\(id).multipart") }

    static func keep(_ body: URL, _ id: String) throws {
        var folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        try FileManager.default.moveItem(at: body, to: Self.body(id))
        // Sending goes on with the phone locked.
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: Self.body(id).path)
    }

    static func remove(_ id: String) { try? FileManager.default.removeItem(at: body(id)) }
    static func removeAll() { try? FileManager.default.removeItem(at: folder) }

    /// A picked file (which can still be in iCloud) under its own name.
    static func copy(_ url: URL) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "np-uploads/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: url.lastPathComponent)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var refused: NSError?
        var failed: (any Error)?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &refused) { readable in
            do { try FileManager.default.copyItem(at: readable, to: copy) } catch { failed = error }
        }
        if let error = refused ?? failed { throw error }
        return copy
    }

    static func removeCopy(_ copy: URL) {
        let folder = copy.deletingLastPathComponent()
        if folder.deletingLastPathComponent().lastPathComponent == "np-uploads" { try? FileManager.default.removeItem(at: folder) }
    }
}

/// A file dropped onto the library, copied out of the drag.
struct DroppedFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .item) { DroppedFile(url: try UploadFiles.copy($0.file)) }
    }
}
