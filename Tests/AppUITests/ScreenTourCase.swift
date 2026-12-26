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
    try checkOpenNoteRow(in: filled)
    filled.buttons["reader.more"].firstMatch.tap()
    XCTAssertTrue(filled.buttons["reader.delete"].waitForExistence(timeout: 30))
    picture(of: filled, "\(name)-6-more")
    // On an iPhone the end of the menu can lie below its edge.
    if UIDevice.current.userInterfaceIdiom == .pad {
      XCTAssertTrue(filled.buttons["reader.reset"].exists, "a page action, to compare with")
    }
    filled.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
    XCTAssertTrue(filled.writeMode.waitForExistence(timeout: 30))
    filled.writeMode.tap()
    XCTAssertTrue(filled.writeMode.waitUntilSelected(), "the writing screen opens")
    XCTAssertTrue(
      filled.descendants(matching: .any)["ink.document"].firstMatch
        .waitForExistence(timeout: 30), "the pages to write on")
    _ = filled.staticTexts["ink.hint"].waitForExistence(timeout: 10)
    picture(of: filled, "\(name)-7-write")
    filled.buttons["reader.more"].firstMatch.tap()
    XCTAssertTrue(filled.buttons["reader.delete"].waitForExistence(timeout: 30))
    picture(of: filled, "\(name)-8-write-more")
    XCTAssertFalse(filled.keyboards.firstMatch.exists, "no keyboard over the page")
    XCTAssertFalse(
      filled.buttons["reader.reset"].exists, "page actions are not offered while writing")
  }

  /// The row of the open note in the iPad sidebar is gray, or has the accent colour when a
  /// keyboard is attached. Its text has to be readable on both.
  @MainActor
  private func checkOpenNoteRow(in app: XCUIApplication) throws {
    guard UIDevice.current.userInterfaceIdiom == .pad else { return }
    let picture = try XCTUnwrap(app.cells.firstMatch.screenshot().image.cgImage)
    // The middle of the row: beside the picture of the note, inside the rounded edge.
    let size = CGSize(width: picture.width, height: picture.height)
    let text = CGRect(
      x: size.width * 0.32, y: size.height * 0.1, width: size.width * 0.36,
      height: size.height * 0.8)
    let middle = UIImage(cgImage: try XCTUnwrap(picture.cropping(to: text)))
    let contrast = try XCTUnwrap(PixelContrast.lowest(in: middle))
    XCTAssertGreaterThanOrEqual(contrast, 4.5, "the open note in the sidebar")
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
