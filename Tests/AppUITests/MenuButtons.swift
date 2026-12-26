import XCTest

/// Items of the reader's menus. On iOS 27 some of them come without the identifier the app
/// gives them, so the English label counts too. The tests that use them run in English.
extension XCUIApplication {
  @MainActor var exportPDFButton: XCUIElement {
    menuButton("reader.exportPDF", label: "Export as PDF")
  }

  @MainActor var shareMarkedButton: XCUIElement {
    menuButton("ink.shareMarked", label: "Share with Handwriting")
  }

  @MainActor var renameButton: XCUIElement { menuButton("note.rename", label: "Rename…") }

  @MainActor var makeQuizButton: XCUIElement {
    menuButton("reader.makeQuiz", label: "Make a Quiz from This Note")
  }

  @MainActor var remindersButton: XCUIElement {
    menuButton("reader.remind", label: "Remind Me to Review")
  }

  @MainActor var removeReminderButton: XCUIElement {
    menuButton("reader.remind.remove", label: "Remove Reminder")
  }

  /// The label's beginning: tests with double-length strings show it twice.
  @MainActor func menuButton(_ identifier: String, label: String) -> XCUIElement {
    buttons.matching(
      NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", identifier, label)
    ).firstMatch
  }
}
