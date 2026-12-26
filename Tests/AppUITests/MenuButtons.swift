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

  @MainActor private func menuButton(_ identifier: String, label: String) -> XCUIElement {
    buttons.matching(
      NSPredicate(format: "identifier == %@ OR label == %@", identifier, label)
    ).firstMatch
  }
}
