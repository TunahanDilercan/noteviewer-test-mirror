import XCTest

/// Walks through the main screens and keeps a picture of each, for looking at the design
/// after a change. Checks only that each screen is reached.
final class ScreenTourTests: XCTestCase {
  @MainActor
  func testTourLight() throws { try tour("light", language: "en", locale: "en_US") }

  @MainActor
  func testTourDarkGerman() throws {
    try tour("dark-de", language: "de", locale: "de_DE", extra: ["-UITestDark"])
  }

  /// The whole interface is mirrored: bars, the grid, menus, the page and the writing tools.
  @MainActor
  func testTourArabic() throws { try tour("rtl-ar", language: "ar", locale: "ar_SA") }

  /// First launch: two questions, then the sample note to write on.
  @MainActor
  func testWelcomeLeadsToTheSampleNote() throws {
    let app = launch(
      ["-UITestWelcome", "-welcomeWasAsked", "NO", "-UITestTips"], language: "en",
      locale: "en_US")
    let exams = app.buttons["welcome.goal.exams"]
    XCTAssertTrue(exams.waitForExistence(timeout: 30))
    picture(of: app, "welcome-1")
    try AccessibilityAudit.run(on: app, overSheet: true)
    let firstTitle = app.staticTexts["welcome.title"].frame.minY
    exams.tap()
    let sample = app.buttons["welcome.place.nowhereYet"]
    XCTAssertTrue(sample.waitForExistence(timeout: 30))
    picture(of: app, "welcome-2")
    XCTAssertEqual(
      app.staticTexts["welcome.title"].frame.minY, firstTitle, accuracy: 1,
      "the question stays in its place")
    try AccessibilityAudit.run(on: app, overSheet: true)
    sample.tap()
    XCTAssertTrue(app.webViews.staticTexts["The Water Cycle"].waitForExistence(timeout: 60))
    let hasTip = app.staticTexts["Write on This Note"].waitForExistence(timeout: 15)
    picture(of: app, "welcome-3-sample-with-tip")
    XCTAssertTrue(hasTip, "the tip points at Write")
  }

  /// Skipping leaves an ordinary empty library, and the answer changes the AI prompt.
  @MainActor
  func testWelcomeCanBeSkippedAndGoalPicksThePrompt() throws {
    let app = launch(
      ["-UITestWelcome", "-welcomeWasAsked", "NO", "-studyGoal", "exams"], language: "en",
      locale: "en_US")
    let skip = app.buttons["welcome.skip"]
    XCTAssertTrue(skip.waitForExistence(timeout: 30))
    skip.tap()
    let prompt = app.buttons["library.emptyAIPrompt"]
    XCTAssertTrue(prompt.waitForExistence(timeout: 30))
    prompt.tap()
    let text = app.staticTexts["aiPrompt.text"]
    XCTAssertTrue(text.waitForExistence(timeout: 30))
    XCTAssertTrue(text.label.contains("at least 15 questions"), "the prompt fits the goal")
  }

  /// Resetting a quiz asks first, beside the button it was asked from; the page comes back.
  @MainActor
  func testResetAnswersAsksFirst() throws {
    let app = launch([], language: "en", locale: "en_US")
    XCTAssertTrue(app.buttons["library.add"].waitForExistence(timeout: 30))
    app.buttons["library.add"].tap()
    let sample = app.buttons["library.menuSample"]
    XCTAssertTrue(sample.waitForExistence(timeout: 30))
    sample.tap()
    let heading = app.webViews.staticTexts["The Water Cycle"]
    XCTAssertTrue(heading.waitForExistence(timeout: 60))
    app.buttons["reader.more"].firstMatch.tap()
    let reset = app.buttons["reader.reset"]
    XCTAssertTrue(reset.waitForExistence(timeout: 30))
    reset.tap()
    let confirm = app.buttons["Reset"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 30))
    picture(of: app, "reset-question")
    confirm.tap()
    XCTAssertTrue(confirm.waitForNonExistence(timeout: 30))
    XCTAssertTrue(heading.waitForExistence(timeout: 60), "the page is back")
    XCTAssertFalse(app.alerts.firstMatch.exists, "nothing went wrong")
  }

  /// The icon as the system draws it. A build without one shows an empty grid here.
  @MainActor
  func testHomeScreenIcon() throws {
    launch([], language: "en", locale: "en_US").terminate()
    let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    XCUIDevice.shared.press(.home)
    // An iPad also shows it in the Dock or the App Library, so there can be several.
    let icons = home.icons.matching(identifier: "AI Viewer")
    XCTAssertTrue(icons.firstMatch.waitForExistence(timeout: 30))
    // New apps land on the last page. Each page gets time to come to rest: a look during the
    // animation misses the icon and ends in the App Library.
    for _ in 0..<4 where shownIcon(in: icons) == nil { home.swipeLeft() }
    picture(of: home, "home-screen")
    let icon = try XCTUnwrap(shownIcon(in: icons), "the icon is on a page of the home screen")
    let close = XCTAttachment(screenshot: icon.screenshot())
    close.name = "home-screen-icon"
    close.lifetime = .keepAlways
    add(close)
  }

  @MainActor
  private func shownIcon(in icons: XCUIElementQuery) -> XCUIElement? {
    let deadline = Date.now.addingTimeInterval(5)
    repeat {
      if let icon = icons.allElementsBoundByIndex.first(where: \.isHittable) { return icon }
      RunLoop.current.run(until: .now.addingTimeInterval(0.5))
    } while Date.now < deadline
    return nil
  }

  @MainActor
  private func tour(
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
  private func picture(of app: XCUIApplication, _ name: String) {
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = name
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  @MainActor
  private func launch(_ extra: [String], language: String, locale: String) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-AppleLanguages", "(\(language))", "-AppleLocale", locale,
    ]
    app.launchArguments += extra
    app.launch()
    return app
  }
}
