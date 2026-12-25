import NPDay
import NPTheme
import SwiftUI

/// The day on the person's other devices, and whether anchors ring here.
struct DaySettingsView: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(DaySync.self) private var sync
    @Environment(DayStore.self) private var day

    var body: some View {
        @Bindable var sync = sync
        SettingsScroll(SettingsPlace.day.title) {
            VStack(alignment: .leading, spacing: 8) {
                SettingToggle(title: "Keep my day in sync",
                              note: "Check-ins, anchors, the minimum day and the brain dump are the same on all your devices. "
                                  + "The talk with Pal isn’t part of it.",
                              isOn: $sync.enabled)
                Text(sync.status).font(theme.secondLine).foregroundStyle(theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
            }
            NPSection("Reminders") {
                switch day.anchorPermission {
                case .allowed, .unknown: Note("Anchors ring on this \(device). Each one can be silent.")
                case .undecided:
                    Note("Anchors don’t ring on this \(device) yet.")
                    Button("Turn on reminders") { day.askForReminders() }.buttonStyle(.npSecondary)
                case .refused:
                    Note("Notifications are off for NeuroPal, so anchors don’t ring on this \(device).")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.npSecondary)
                }
            }
        }
        .onAppear { day.refreshAnchorReminders() }
    }

    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
}
