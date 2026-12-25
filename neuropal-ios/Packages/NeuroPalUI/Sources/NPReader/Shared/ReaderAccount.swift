import Foundation
import NPCore

/// The reader's part of forgetting an account (the app calls this from
/// `AppSession.onSessionEnd`, beside `AccountTraces.remove()`): the voice
/// stops, the lock screen clears, uploads end, and everything kept on this
/// device goes: texts, covers, places, marks.
///
/// It runs at every signed-out start too, before the first screen, so it makes
/// nothing that isn't there: no speech synthesizer only to stop it, and the
/// files are deleted away from the main thread.
public enum ReaderAccount {
    @MainActor public static func forget() {
        ReadAloudPlayer.existing?.stop()
        ReaderSync.stop()
        UploadCenter.shared.forget()
        OfflineCopies.shared.forget()
        CoverLoader.forget()
        ContinueReading.forgetShown()
        ReaderStores.endAccount()
    }
}
