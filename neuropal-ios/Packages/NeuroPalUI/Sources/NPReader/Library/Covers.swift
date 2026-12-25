import ImageIO
import NPCore
import NPReading
import NPTheme
import SwiftUI

/// A document's cover: its own when the server has one, else the drawn one.
struct CoverImage: View {
    @Environment(AppSession.self) private var session
    let document: NPDocument
    @State private var picture: UIImage?

    var body: some View {
        CoverView(title: document.title, author: document.byline, picture: picture ?? CoverLoader.known(document))
            .task(id: "\(document.id) \(document.version) \(document.hasCover)") { picture = await CoverLoader.load(document, session.api) }
            .accessibilityHidden(true) // the title stands beside it
    }
}

/// Covers from the server, kept on this device and, small, in memory.
@MainActor
enum CoverLoader {
    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 100
        return cache
    }()

    private static func key(_ d: NPDocument) -> NSString { "\(d.id) \(d.version)" as NSString }

    static func known(_ d: NPDocument) -> UIImage? { d.hasCover ? memory.object(forKey: key(d)) : nil }

    static func load(_ d: NPDocument, _ api: any NeuroPalAPI) async -> UIImage? {
        guard d.hasCover else { return nil }
        if let picture = known(d) { return picture }
        let shelf = ReaderStores.shelf
        let picture = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let data = await data(d, api, shelf) else { return nil }
            return small(data)
        }.value
        if let picture { memory.setObject(picture, forKey: key(d)) }
        return picture
    }

    /// The picture as the server sent it.
    nonisolated static func data(_ d: NPDocument, _ api: any NeuroPalAPI, _ shelf: DocumentShelf) async -> Data? {
        if let data = shelf.cover(d.id, version: d.version) { return data }
        guard d.hasCover, let data = try? await api.cover(documentID: d.id, width: 480), small(data) != nil else { return nil }
        shelf.saveCover(d.id, version: d.version, data)
        return data
    }

    /// Decoded away from the main thread, no larger than a cell shows it.
    private nonisolated static func small(_ data: Data) -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 780]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    static func forget() { memory.removeAllObjects() }
}
