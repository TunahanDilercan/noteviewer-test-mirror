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
  var isWelcomePresented = false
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

  func present(_ error: UserFacingError) {
    presentedError = PresentedError(error: error)
  }
}

/// Wraps an error so SwiftUI can present it once.
struct PresentedError: Identifiable {
  let id = UUID()
  let error: UserFacingError
}
