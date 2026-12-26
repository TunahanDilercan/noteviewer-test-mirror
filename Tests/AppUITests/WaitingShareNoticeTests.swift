import XCTest

/// A shared note that could not be added yet: the library says so above the list and offers
/// Try Again. On iPad the list is beside the page, where the tool picker floats over the
/// lower edge of both while writing.
final class WaitingShareNoticeTests: XCTestCase {
  @MainActor
  func testWaitingNoteIsShownAndAddedByTryAgain() throws {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-UITestWaitingShares", "-AppleLanguages", "(en)", "-AppleLocale",
      "en_US",
    ]
    app.launch()
    let tryAgain = app.buttons["library.waitingShares.tryAgain"]
    XCTAssertTrue(tryAgain.waitForExistence(timeout: 60), "said that a note is waiting")
    picture(of: app, "waiting-shares")
    expectTitleAbove(tryAgain, in: app)
    try AccessibilityAudit.run(on: app)

    if UIDevice.current.userInterfaceIdiom == .pad { try startWritingOnTheSample(in: app) }

    // Trying too early changes nothing: the notice stays until the note is in.
    let isAdded = Poll.until(timeout: 60) {
      if tryAgain.exists, tryAgain.isEnabled { tryAgain.tap() }
      return !tryAgain.waitForExistence(timeout: 2)
    }
    XCTAssertTrue(isAdded, "gone once the note is in the library")
    XCTAssertTrue(app.cells.staticTexts["Waiting Lesson"].firstMatch.waitForExistence(timeout: 30))
    picture(of: app, "waiting-shares-added")
  }

  @MainActor
  private func startWritingOnTheSample(in app: XCUIApplication) throws {
    app.buttons["library.add"].tap()
    app.buttons["library.menuSample"].tap()
    XCTAssertTrue(app.webViews.staticTexts["The Water Cycle"].waitForExistence(timeout: 30))
    app.writeMode.tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["ink.document"].waitForExistence(timeout: 30))
    picture(of: app, "waiting-shares-writing")
    let notice = app.descendants(matching: .any)["library.waitingShares"].firstMatch
    expectTitleAbove(notice, in: app)
    try AccessibilityAudit.run(on: app, inside: notice)
  }

  /// The notice once lay over the title and hid it.
  @MainActor
  private func expectTitleAbove(_ element: XCUIElement, in app: XCUIApplication) {
    let title = app.staticTexts["Notes"].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 15))
    XCTAssertTrue(title.isHittable, "the title can be seen")
    XCTAssertLessThanOrEqual(title.frame.maxY, element.frame.minY + 1)
  }

  @MainActor
  private func picture(of app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
