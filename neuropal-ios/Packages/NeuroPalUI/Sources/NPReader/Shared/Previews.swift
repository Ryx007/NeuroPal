#if DEBUG
import NPCore
import NPTheme
import SwiftUI

/// The library and a book on the fixtures.
private struct Preview: View {
    @State private var session = AppSession(
        host: URL(string: "https://mock.neuropal.invalid")!,
        store: MemorySessionStore(StoredSession(host: "https://mock.neuropal.invalid", token: "mock-token", user: MockFixtures.user)),
        makeAPI: { host in MockNeuroPalAPI(host: host, latency: .zero) })
    @State private var nav = AppNavigator()
    @State private var prefs = AppPreferences(defaults: nil)
    let theme: NPTheme
    var document: String?

    var body: some View {
        LibraryRootView()
            .environment(session)
            .environment(nav)
            .environment(prefs)
            .npTheme(theme)
            .task { nav.openDocumentID = document }
    }
}

#Preview("Library") { Preview(theme: .classic) }
#Preview("Reader") { Preview(theme: .signal, document: MockFixtures.paperID) }
#endif
