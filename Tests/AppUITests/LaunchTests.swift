import XCTest

/// Launch, localization, accessibility and the paste import flow on a clean in-memory store.
final class LaunchTests: XCTestCase {
  @MainActor
  func testLaunchInEnglishShowsEmptyLibrary() throws {
    let app = launch(language: "en", locale: "en_US")
    XCTAssertTrue(app.staticTexts["No notes yet"].waitForExistence(timeout: 30))
  }

  /// The other tests use throwaway storage, which skips the work only the real library
  /// does at launch. This one opens the real one and gives that work time to finish.
  @MainActor
  func testRealLibraryOpensAndStaysOpen() throws {
    let app = XCUIApplication()
    app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launchArguments += ["-welcomeWasAsked", "YES"]
    app.launch()
    XCTAssertTrue(app.buttons["library.add"].waitForExistence(timeout: 30))
    XCTAssertFalse(app.wait(for: .notRunning, timeout: 8), "the app closed after launch")
    XCTAssertEqual(app.state, .runningForeground)
  }

  /// Fails if the German catalog is missing from the bundle (we would see English).
  @MainActor
  func testLaunchInGermanUsesGermanCatalogs() throws {
    let app = launch(language: "de", locale: "de_DE")
    XCTAssertTrue(app.staticTexts["Noch keine Notizen"].waitForExistence(timeout: 30))
    XCTAssertTrue(app.buttons["Notiz öffnen"].exists)
  }

  @MainActor
  func testPastedHTMLBecomesANote() throws {
    let app = launch(language: "en", locale: "en_US")
    let pasteButton = app.buttons["Paste Page Code"].firstMatch
    XCTAssertTrue(pasteButton.waitForExistence(timeout: 30))
    pasteButton.tap()

    let editor = app.textViews["paste.editor"]
    XCTAssertTrue(editor.waitForExistence(timeout: 30))
    editor.tap()
    editor.typeText(
      "<!DOCTYPE html><html><head><title>UI Test Note</title></head><body><p>Hi</p></body></html>")
    app.buttons["paste.open"].tap()

    // The new note opens in the reader, titled from the document's <title>.
    XCTAssertTrue(app.navigationBars["UI Test Note"].waitForExistence(timeout: 30))
    XCTAssertTrue(app.webViews.staticTexts["Hi"].waitForExistence(timeout: 30))
  }

  /// First launch: Open Note is the main action with Explore Sample Note right after it;
  /// pasting page code comes later as a second path (docs/14, 3 December decision).
  @MainActor
  func testEmptyLibraryLeadsWithOpenNoteAndSample() throws {
    let app = launch(language: "en", locale: "en_US")
    let open = app.buttons["library.openNote"]
    XCTAssertTrue(open.waitForExistence(timeout: 30))
    let sample = app.buttons["library.trySample"]
    let paste = app.buttons["library.emptyPaste"]
    XCTAssertEqual(open.label, "Open Note")
    XCTAssertEqual(sample.label, "Explore Sample Note")
    XCTAssertEqual(paste.label, "Paste Page Code")
    XCTAssertLessThan(open.frame.minY, sample.frame.minY)
    XCTAssertLessThan(sample.frame.minY, paste.frame.minY)
  }

  /// The file help names the .html file at the moment of choosing, tells someone with
  /// only a link that the app does not download websites, and leads to pasting.
  @MainActor
  func testLinkHelpExplainsFileAndLeadsToPaste() throws {
    let app = launch(language: "en", locale: "en_US")
    let help = app.buttons["library.linkHelp"]
    XCTAssertTrue(help.waitForExistence(timeout: 30))
    help.tap()
    let alert = app.alerts["Which Files Open?"]
    XCTAssertTrue(alert.waitForExistence(timeout: 30))
    for phrase in [".html file", "doesn’t download websites", "single HTML file"] {
      let text = alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", phrase))
      XCTAssertTrue(text.firstMatch.exists, phrase)
    }
    alert.buttons["Paste Page Code"].tap()
    XCTAssertTrue(app.textViews["paste.editor"].waitForExistence(timeout: 30))
  }

  @MainActor
  func testEmptyLibraryPassesAccessibilityAudit() throws {
    let app = launch(language: "en", locale: "en_US")
    XCTAssertTrue(app.staticTexts["No notes yet"].waitForExistence(timeout: 30))
    try AccessibilityAudit.run(on: app)
  }

  /// On iPad (regular width) the library and the detail column are side by side.
  @MainActor
  func testRegularWidthShowsLibraryAndDetailTogether() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad layout only")
    let app = launch(language: "en", locale: "en_US")
    XCUIDevice.shared.orientation = .landscapeLeft
    // The next test's app would start on its side, and its pictures would be cut off.
    defer { XCUIDevice.shared.orientation = .portrait }
    XCTAssertTrue(app.staticTexts["No notes yet"].waitForExistence(timeout: 30))
    XCTAssertTrue(app.staticTexts["library.emptySidebar"].waitForExistence(timeout: 30))
    XCTAssertTrue(app.buttons["library.openNote"].isHittable, "ways to start, not an empty area")
    try AccessibilityAudit.run(on: app)
  }

  /// Double-length pseudo-language: every string twice as long (German/Finnish worst case).
  @MainActor
  func testDoubleLengthStringsPassAccessibilityAudit() throws {
    let app = launch(language: "en", locale: "en_US", extra: ["-NSDoubleLocalizedStrings", "YES"])
    XCTAssertTrue(app.buttons["library.trySample"].waitForExistence(timeout: 30))
    try AccessibilityAudit.run(on: app)
  }

  /// Right-to-left pseudo-language: the layout must mirror without clipping.
  @MainActor
  func testRightToLeftLayoutPassesAccessibilityAudit() throws {
    let app = launch(
      language: "en", locale: "en_US",
      extra: ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
    XCTAssertTrue(app.staticTexts["No notes yet"].waitForExistence(timeout: 30))
    try AccessibilityAudit.run(on: app)
  }

  @MainActor
  private func launch(
    language: String, locale: String, extra: [String] = []
  )
    -> XCUIApplication
  {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-AppleLanguages", "(\(language))", "-AppleLocale", locale,
    ]
    app.launchArguments += extra
    app.launch()
    return app
  }
}
