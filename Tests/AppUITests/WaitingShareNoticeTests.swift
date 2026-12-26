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
    try AccessibilityAudit.run(on: app)

    if UIDevice.current.userInterfaceIdiom == .pad { startWritingOnTheSample(in: app) }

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
  private func startWritingOnTheSample(in app: XCUIApplication) {
    app.buttons["library.add"].tap()
    app.buttons["library.menuSample"].tap()
    XCTAssertTrue(app.webViews.staticTexts["The Water Cycle"].waitForExistence(timeout: 30))
    app.writeMode.tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["ink.document"].waitForExistence(timeout: 30))
    picture(of: app, "waiting-shares-writing")
  }

  @MainActor
  private func picture(of app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
