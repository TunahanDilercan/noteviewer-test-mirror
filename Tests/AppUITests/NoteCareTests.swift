import XCTest

/// Small repairs a note from an AI needs: a name that says what it is, and a way to ask for
/// a file that works offline.
final class NoteCareTests: ScreenTourCase {
  @MainActor
  func testRenamedNoteIsNamedInTheReader() {
    let app = open(
      "<!DOCTYPE html><html><head><title>Document</title></head><body>Cell</body></html>")
    app.buttons["reader.more"].firstMatch.tap()
    let rename = app.buttons["note.rename"].firstMatch
    XCTAssertTrue(rename.waitForExistence(timeout: 30))
    rename.tap()

    let field = app.alerts.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 30))
    XCTAssertEqual(field.value as? String, "Document", "starts with the name it has")
    picture(of: app, "rename")
    field.tap()
    field.typeText(" 2")
    app.alerts.buttons["Rename"].tap()
    XCTAssertTrue(
      app.navigationBars["Document 2"].waitForExistence(timeout: 30), "the reader shows it")
  }

  @MainActor
  func testOnlineNoteOffersTheRequestForItsAI() throws {
    let app = open(
      """
      <!DOCTYPE html><html><head><title>Online</title>
      <script src="https://example.com/missing.js"></script></head><body>Cell</body></html>
      """)
    let copy = app.buttons["reader.copyFixPrompt"]
    XCTAssertTrue(copy.waitForExistence(timeout: 30))
    XCTAssertEqual(copy.label, "Copy AI Prompt")
    picture(of: app, "online-notice")
    try AccessibilityAudit.run(on: app)
    copy.tap()
    XCTAssertTrue(Poll.until(timeout: 10) { copy.label == "Prompt Copied" })
  }

  @MainActor
  private func open(_ html: String) -> XCUIApplication {
    let app = launch(
      ["-UITestImportHTML", Data(html.utf8).base64EncodedString()], language: "en",
      locale: "en_US")
    XCTAssertTrue(app.buttons["reader.more"].firstMatch.waitForExistence(timeout: 60))
    return app
  }
}
