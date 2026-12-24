import XCTest

/// The walk through the main screens, shared by the tests that keep pictures of them.
class ScreenTourCase: XCTestCase {
  @MainActor
  func tour(
    _ name: String, language: String, locale: String, extra: [String] = []
  ) throws {
    let app = launch(extra, language: language, locale: locale)
    XCTAssertTrue(app.buttons["library.openNote"].waitForExistence(timeout: 30))
    picture(of: app, "\(name)-1-empty")
    app.buttons["library.emptyAIPrompt"].tap()
    XCTAssertTrue(app.buttons["aiPrompt.close"].waitForExistence(timeout: 30))
    picture(of: app, "\(name)-2-ai-prompt")
    app.terminate()

    let filled = launch(["-UITestSeedFolders"] + extra, language: language, locale: locale)
    XCTAssertTrue(filled.buttons["library.add"].waitForExistence(timeout: 30))
    XCTAssertTrue(filled.cells.firstMatch.waitForExistence(timeout: 30))
    picture(of: filled, "\(name)-3-library")
    filled.buttons["library.add"].tap()
    let sample = filled.buttons["library.menuSample"]
    XCTAssertTrue(sample.waitForExistence(timeout: 30))
    picture(of: filled, "\(name)-4-add-menu")
    sample.tap()
    XCTAssertTrue(filled.webViews.staticTexts.firstMatch.waitForExistence(timeout: 60))
    picture(of: filled, "\(name)-5-page")
    filled.buttons["reader.more"].firstMatch.tap()
    XCTAssertTrue(filled.buttons["reader.delete"].waitForExistence(timeout: 30))
    picture(of: filled, "\(name)-6-more")
    filled.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
    XCTAssertTrue(filled.writeMode.waitForExistence(timeout: 30))
    filled.writeMode.tap()
    XCTAssertTrue(filled.writeMode.waitUntilSelected(), "the writing screen opens")
    _ = filled.staticTexts["ink.hint"].waitForExistence(timeout: 10)
    picture(of: filled, "\(name)-7-write")
    filled.buttons["reader.more"].firstMatch.tap()
    XCTAssertTrue(filled.buttons["reader.delete"].waitForExistence(timeout: 30))
    picture(of: filled, "\(name)-8-write-more")
    XCTAssertFalse(filled.keyboards.firstMatch.exists, "no keyboard over the page")
    XCTAssertFalse(
      filled.buttons["reader.exportPDF"].exists, "page actions are not offered while writing")
  }

  @MainActor
  func picture(of app: XCUIApplication, _ name: String) {
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = name
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  @MainActor
  func launch(_ extra: [String], language: String, locale: String) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-AppleLanguages", "(\(language))", "-AppleLocale", locale,
    ]
    app.launchArguments += extra
    app.launch()
    return app
  }
}
