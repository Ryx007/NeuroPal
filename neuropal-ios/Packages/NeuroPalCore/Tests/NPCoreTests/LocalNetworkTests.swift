import Foundation
import Testing
@testable import NPCore

/// A new server address, on a phone that is still being asked about the local network.
@MainActor
@Suite("A server at home")
struct LocalNetworkTests {
    /// Refused the first `silent` times, like requests under iOS's question.
    private func session(silent: Int) -> (AppSession, () -> Int) {
        final class Count: @unchecked Sendable { var probes = 0 }
        let count = Count()
        let session = AppSession(host: AppSession.defaultHost, store: MemorySessionStore()) { host in
            let api = MockNeuroPalAPI(host: host, token: nil, latency: .zero)
            api.onAuthConfig = {
                count.probes += 1
                if count.probes <= silent { throw APIError.offline }
            }
            return api
        }
        return (session, { count.probes })
    }

    @Test func theFirstConnectWaitsForTheAnswerToTheQuestion() async {
        let (session, probes) = session(silent: 2)
        let home = URL(string: "http://192.168.1.20:4000")!
        #expect(await session.serverAnswers(at: home, patience: .seconds(10), every: .milliseconds(5)))
        #expect(probes() == 3)
    }

    @Test func itGivesUpAfterAWhile() async {
        let (session, _) = session(silent: .max)
        let home = URL(string: "http://mac-mini.local:4000")!
        #expect(!(await session.serverAnswers(at: home, patience: .milliseconds(40), every: .milliseconds(5))))
    }

    @Test func aServerOnTheInternetIsAskedOnce() async {
        let (session, probes) = session(silent: 2)
        #expect(!(await session.serverAnswers(at: URL(string: "https://api.example.org")!, patience: .seconds(10))))
        #expect(probes() == 1)
    }

    @Test func whichAddressesIOSAsksAbout() {
        for (address, asked) in [("http://192.168.1.20:4000", true), ("https://10.0.0.2", true), ("http://mac.local", true),
                                 ("http://100.100.1.1:4000", false), ("http://localhost:4000", false), ("https://api.example.org", false)] {
            #expect(ServerAddress.isOnLocalNetwork(URL(string: address)!) == asked, "\(address)")
        }
    }
}
