import Core
import CoreSpotlight
import SwiftUI
import TipKit

@main
struct HTMLAIViewerApp: App {
  /// The library, shared by all windows. UI tests use throwaway storage but the build's
  /// real Pro setting, so Pro gating is exercised exactly as users see it.
  @State private var opener = LibraryOpener { try AppDependencies.open() }

  init() {
    ReminderTaps.shared.listen()
    // Without a store tips stay hidden, which is right for UI tests that do not ask.
    if UITestSupport.forgetsTips { try? Tips.resetDatastore() }
    if UITestSupport.allowsTips { try? Tips.configure() }
  }

  var body: some Scene {
    // A window opened for one note carries its id; the first window has none.
    WindowGroup(for: UUID.self) { $noteID in
      LibraryRootView(opener: opener, windowNoteID: $noteID)
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
          if let id = SystemSearchIndex.noteID(in: activity) {
            NoteRequests.shared.waiting = .note(id)
          }
        }
    }
  }
}
