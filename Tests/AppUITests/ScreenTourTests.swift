import XCTest

/// Walks through the main screens and keeps a picture of each, for looking at the design
/// after a change. Checks only that each screen is reached.
final class ScreenTourTests: ScreenTourCase {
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
    let focus = app.staticTexts["aiPrompt.focus"]
    XCTAssertTrue(focus.waitForExistence(timeout: 30))
    XCTAssertTrue(focus.label.contains("at least 15 questions"), "the prompt fits the goal")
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
    let icons = home.icons.matching(identifier: "Noteviewer")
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
}
