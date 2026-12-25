import XCTest

/// The free "Make a Note with AI" screen: read, copy or share the prompt, then paste
/// the AI's reply into the existing paste sheet. No AI request is made in the app.
final class AIPromptTests: XCTestCase {
  /// iPhone and iPad: empty library → prompt is readable → copy confirms → Paste AI Reply
  /// opens the paste sheet → the pasted reply becomes a note.
  @MainActor
  func testPromptLeadsToPasteSheetAndANote() throws {
    let app = launch()
    let open = app.buttons["library.emptyAIPrompt"]
    XCTAssertTrue(open.waitForExistence(timeout: 30))
    open.tap()

    let prompt = app.staticTexts["aiPrompt.text"]
    XCTAssertTrue(prompt.waitForExistence(timeout: 30))
    XCTAssertTrue(prompt.label.contains("self-contained HTML file"), "shared Import.aiPrompt")
    XCTAssertTrue(app.staticTexts["aiPrompt.focus"].exists, "the sentence for the study goal")

    app.buttons["aiPrompt.copy"].tap()
    let copied = NSPredicate(format: "label == %@", "Prompt Copied")
    expectation(for: copied, evaluatedWith: app.buttons["aiPrompt.copy"])
    waitForExpectations(timeout: 20)
    XCTAssertTrue(app.buttons["aiPrompt.share"].exists)

    let pasteReply = app.buttons["aiPrompt.pasteReply"]
    scrollUntilHittable(pasteReply, in: app)
    pasteReply.tap()

    let editor = app.textViews["paste.editor"]
    XCTAssertTrue(editor.waitForExistence(timeout: 30), "paste sheet follows the prompt sheet")
    XCTAssertFalse(prompt.exists)
    editor.tap()
    editor.typeText(
      "<!DOCTYPE html><html><head><title>AI Reply Note</title></head><body><p>From AI</p>"
        + "</body></html>")
    app.buttons["paste.open"].tap()
    // Often the first page of the whole run: WebKit itself starts here.
    XCTAssertTrue(app.webViews.staticTexts["From AI"].waitForExistence(timeout: 60))
  }

  /// Open note → More → the note's text and the prompt → the reply becomes a second note.
  @MainActor
  func testQuizFromANote() throws {
    let html =
      "<!DOCTYPE html><html><head><title>Cells</title></head><body><p>Mitosis makes two cells."
      + "</p></body></html>"
    let app = launch(extra: ["-UITestImportHTML", Data(html.utf8).base64EncodedString()])
    XCTAssertTrue(
      app.webViews.staticTexts["Mitosis makes two cells."].waitForExistence(timeout: 60))
    app.buttons["reader.more"].firstMatch.tap()
    let item = app.buttons["reader.makeQuiz"]
    XCTAssertTrue(item.waitForExistence(timeout: 30))
    item.tap()

    let text = app.textViews["quiz.text"]
    scrollUntilHittable(text, in: app)
    expectation(
      for: NSPredicate(format: "value CONTAINS %@", "Mitosis makes two cells."), evaluatedWith: text
    )
    waitForExpectations(timeout: 20)
    try AccessibilityAudit.run(on: app, overSheet: true)

    let copy = app.buttons["aiPrompt.copy"]
    scrollUntilHittable(copy, in: app)
    copy.tap()
    expectation(for: NSPredicate(format: "label == %@", "Prompt Copied"), evaluatedWith: copy)
    waitForExpectations(timeout: 20)

    let pasteReply = app.buttons["aiPrompt.pasteReply"]
    scrollUntilHittable(pasteReply, in: app)
    pasteReply.tap()
    XCTAssertTrue(app.textViews["paste.editor"].waitForExistence(timeout: 30))
  }

  /// Closing the screen does not open the paste sheet.
  @MainActor
  func testCloseReturnsToLibrary() throws {
    let app = launch()
    app.buttons["library.emptyAIPrompt"].firstMatch.tap()
    let close = app.buttons["aiPrompt.close"]
    XCTAssertTrue(close.waitForExistence(timeout: 30))
    close.tap()
    XCTAssertTrue(app.staticTexts["No notes yet"].waitForExistence(timeout: 30))
    XCTAssertFalse(app.textViews["paste.editor"].exists)
  }

  /// Largest accessibility text size: everything is reachable by scrolling and the
  /// audit passes (no clipped SwiftUI text, all buttons labelled).
  @MainActor
  func testLargestTextScrollsAndPassesAudit() throws {
    let app = launch(extra: [
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ])
    let open = app.buttons["library.emptyAIPrompt"]
    scrollUntilHittable(open, in: app)
    open.tap()
    let prompt = app.staticTexts["aiPrompt.text"]
    XCTAssertTrue(prompt.waitForExistence(timeout: 30))
    try AccessibilityAudit.run(on: app, overSheet: true)

    scrollUntilHittable(prompt, in: app)
    try AccessibilityAudit.run(on: app, overSheet: true)

    let pasteReply = app.buttons["aiPrompt.pasteReply"]
    scrollUntilHittable(pasteReply, in: app)
    XCTAssertTrue(pasteReply.isHittable)
    try AccessibilityAudit.run(on: app, overSheet: true)
  }

  /// iPad: the screen also opens from the Add menu in landscape and passes the audit
  /// as a sheet over the split view.
  @MainActor
  func testIPadOpensFromAddMenu() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad layout only")
    let app = launch()
    XCUIDevice.shared.orientation = .landscapeLeft
    let add = app.buttons["library.add"]
    XCTAssertTrue(add.waitForExistence(timeout: 30))
    add.tap()
    let item = app.buttons["library.menuAIPrompt"]
    XCTAssertTrue(item.waitForExistence(timeout: 30))
    item.tap()
    XCTAssertTrue(app.staticTexts["aiPrompt.text"].waitForExistence(timeout: 30))
    try AccessibilityAudit.run(on: app, overSheet: true)
    // The prompt continues below the sheet's edge: audit its end too.
    scrollUntilHittable(app.buttons["aiPrompt.pasteReply"], in: app)
    try AccessibilityAudit.run(on: app, overSheet: true)
    XCUIDevice.shared.orientation = .portrait
  }

  /// Scrolls until the element is on screen. It may not exist before that (lazy
  /// containers create rows only when they scroll in).
  @MainActor
  private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
    _ = element.waitForExistence(timeout: 5)
    var swipes = 0
    while !(element.exists && element.isHittable) && swipes < 12 {
      app.swipeUp()
      swipes += 1
    }
    XCTAssertTrue(element.exists && element.isHittable, "reachable by scrolling")
  }

  @MainActor
  private func launch(extra: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launchArguments += extra
    app.launch()
    return app
  }
}
