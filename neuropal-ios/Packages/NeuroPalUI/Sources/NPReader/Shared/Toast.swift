import NPTheme
import SwiftUI

/// What just happened, for six seconds, with the way back when there is one
/// (that stays while VoiceOver runs: getting to it takes longer).
struct Toast: Equatable {
    let id = UUID()
    let text: String
    var undo: (@MainActor () -> Void)?
    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

struct ToastView: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Binding var toast: Toast?

    var body: some View {
        VStack {
            Spacer()
            if let toast {
                HStack(spacing: 16) {
                    Text(toast.text)
                        .font(theme.font(.body, size: 15, relativeTo: .callout))
                        .foregroundStyle(theme.surface)
                        .fixedSize(horizontal: false, vertical: true)
                    if let undo = toast.undo {
                        Button("Undo") {
                            undo()
                            self.toast = nil
                        }
                        .font(theme.font(.bodyBold, size: 15, relativeTo: .callout))
                        .foregroundStyle(theme.surface)
                        .underline()
                        .frame(minHeight: 48)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, toast.undo == nil ? 14 : 0)
                .background(theme.onSurface, in: theme.controlShape)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .task(id: toast.id) {
                    AccessibilityNotification.Announcement(toast.undo == nil ? toast.text : "\(toast.text) Undo is at the end of the screen.").post()
                    if voiceOver, toast.undo != nil { return }
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled, self.toast?.id == toast.id { self.toast = nil }
                }
            }
        }
    }
}
