import Foundation
import NPCore

/// The reader's part of forgetting an account (the app calls this from
/// `AppSession.onSessionEnd`, beside `AccountTraces.remove()`): the voice
/// stops, the lock screen clears, uploads end, and what is kept on this device
/// goes: texts, covers, places, marks, flashcards. When it was the server that
/// ended the session, the last three wait for the same account
/// (NPReading/DocumentShelves.swift).
///
/// It runs at every signed-out start too, before the first screen, so it makes
/// nothing that isn't there: no speech synthesizer only to stop it, and the
/// files are deleted away from the main thread.
public enum ReaderAccount {
    /// The app opens for this account: its own shelf.
    @MainActor public static func use(server: String, user: String) {
        guard ReaderStores.use(server: server, user: user) else { return }
        ReaderSync.stop()
        OfflineCopies.shared.forget()
        CoverLoader.forget()
    }

    /// - Parameter left: the person signed out or deleted the account.
    @MainActor public static func forget(left: Bool) {
        ReadAloudPlayer.existing?.stop()
        ReaderSync.stop()
        UploadCenter.shared.forget()
        OfflineCopies.shared.forget()
        CoverLoader.forget()
        ContinueReading.forgetShown()
        ReaderStores.endAccount(left: left)
    }
}
