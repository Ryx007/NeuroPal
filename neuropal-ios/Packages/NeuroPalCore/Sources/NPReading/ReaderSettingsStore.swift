// The reader's display options on this device. The reader edits them (its
// Display options); any other screen may read them.
import Foundation
import Observation

@MainActor
@Observable
public final class ReaderSettingsStore {
    public static let shared = ReaderSettingsStore()

    public var settings: ReaderSettings { didSet { if settings != oldValue { save() } } }
    /// What the voice does with an equation.
    public var equations: SpokenText.Equations { didSet { if equations != oldValue { save() } } }
    /// The voice chosen for each language ("en" → its identifier).
    public var voices: [String: String] { didSet { if voices != oldValue { save() } } }
    /// Keys without a modifier (B, T, …) on a hardware keyboard.
    public var singleKeys: Bool { didSet { if singleKeys != oldValue { save() } } }

    private struct Stored: Codable {
        var settings: ReaderSettings
        var equations: SpokenText.Equations?
        var voices: [String: String]?
        var singleKeys: Bool?
    }

    /// What earlier versions kept beside the voice (`AppPreferences`).
    private struct Earlier: Decodable {
        var readerFont: String?
        var readerFontSize: Double?
        var readerLineSpacing: Double?
        var readerBackground: String?
        var followAlong: Bool?
    }

    @ObservationIgnored private let defaults: UserDefaults?
    private static let key = "np.reader.v1"

    /// - Parameter defaults: nil keeps everything in memory (previews, screenshots, tests).
    public init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        let s = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        settings = s?.settings ?? Self.migrated(defaults?.data(forKey: "np.preferences.v1"))
        equations = s?.equations ?? .name
        voices = s?.voices ?? [:]
        singleKeys = s?.singleKeys ?? true
    }

    static func migrated(_ data: Data?) -> ReaderSettings {
        var s = ReaderSettings()
        guard let data, let old = try? JSONDecoder().decode(Earlier.self, from: data) else { return s }
        switch old.readerFont {
        case "AtkinsonHyperlegible-Regular": s.font = .atkinson
        case "Inter-Regular": s.font = .inter
        case "Lora-Regular", "Fraunces-Regular": s.font = .serif
        case "JetBrainsMono-Regular": s.font = .mono
        default: break
        }
        s.size = ReaderSettings.sizes.fit(old.readerFontSize, or: s.size)
        if let size = old.readerFontSize, size > 0, let extra = old.readerLineSpacing {
            s.lineHeight = ReaderSettings.lineHeights.fit(1.2 + extra / size, or: s.lineHeight)
        }
        s.page = old.readerBackground.flatMap(PageColour.init(rawValue:)) ?? s.page
        s.follow = old.followAlong ?? s.follow
        return s
    }

    private func save() {
        guard let defaults, let data = try? JSONEncoder().encode(Stored(settings: settings, equations: equations, voices: voices, singleKeys: singleKeys)) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
