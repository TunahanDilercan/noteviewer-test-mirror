import Core
import Foundation
import Observation
import Persistence

/// Per-window navigation state: the selected note and what is presented over it.
@Observable
@MainActor
final class AppRouter {
  var selectedNoteID: UUID?
  var isFileImporterPresented = false
  var isPasteSheetPresented = false
  var isAIPromptSheetPresented = false
  /// Set by the AI prompt sheet; the paste sheet opens once that sheet is gone,
  /// because SwiftUI presents only one sheet at a time.
  var opensPasteAfterAIPrompt = false
  var isProSheetPresented = false
  var isSupportPresented = false
  var isWelcomePresented = false
  /// A reminder was wanted but notifications are off for the app.
  var isReminderPermissionMissing = false
  /// The note of a tapped reminder that could not be looked up yet.
  var unopenedReminder: UUID?
  /// The last welcome answer. What it opens is presented once that sheet is gone.
  var firstNotePlace: FirstNotePlace?
  /// The note whose folder is being chosen.
  var movingNote: NoteSummary?
  /// The note the user asked to delete, until they confirm.
  var deletingNote: NoteSummary?
  var presentedError: PresentedError?

  func aiPromptSheetDismissed() {
    guard opensPasteAfterAIPrompt else { return }
    opensPasteAfterAIPrompt = false
    isPasteSheetPresented = true
  }

  func takeFirstNotePlace() -> FirstNotePlace? {
    defer { firstNotePlace = nil }
    return firstNotePlace
  }

  /// Something is shown over the library or the note.
  var isPresenting: Bool {
    isFileImporterPresented || isPasteSheetPresented || isAIPromptSheetPresented
      || isProSheetPresented || isSupportPresented || isWelcomePresented
      || isReminderPermissionMissing
      || movingNote != nil || deletingNote != nil || presentedError != nil
  }

  /// Opens a note the user asked for outside this window's list; sheets make way for it.
  func show(_ noteID: UUID) {
    isFileImporterPresented = false
    isPasteSheetPresented = false
    isAIPromptSheetPresented = false
    isProSheetPresented = false
    isSupportPresented = false
    isWelcomePresented = false
    movingNote = nil
    selectedNoteID = noteID
  }

  func present(_ error: UserFacingError) {
    presentedError = PresentedError(error: error)
  }
}

/// Wraps an error so SwiftUI can present it once.
struct PresentedError: Identifiable {
  let id = UUID()
  let error: UserFacingError
}
