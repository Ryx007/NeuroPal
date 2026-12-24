import NPTheme
import SwiftUI

struct AboutSettingsView: View {
    @Environment(\.npTheme) private var theme

    var body: some View {
        SettingsScroll(SettingsPlace.about.title) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Your documents and your day are on your own server and your own devices.")
                Text("Questions you ask are answered by the AI service your server uses. Nothing you read, write or ask is used to train it.")
                Text("There are no ads, and nobody is told how you use the app.")
            }
            .font(theme.bodyFont)
            .foregroundStyle(theme.onSurface)
            .fixedSize(horizontal: false, vertical: true)
            Note("NeuroPal \(Self.version)")
        }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1")\(build.isEmpty ? "" : " (\(build))")"
    }
}
