import XCTest

/// Privacy & Feedback: what is offered with and without configured addresses.
final class SupportTests: ScreenTourCase {
  @MainActor
  func testPolicyAndFeedbackAreOffered() throws {
    let app = launch(["-UITestContacts"], language: "en", locale: "en_US")
    openSupport(in: app)
    XCTAssertTrue(element("support.privacyPolicy", in: app).exists)
    XCTAssertTrue(element("support.sendFeedback", in: app).exists)
    XCTAssertEqual(element("support.address", in: app).label, "help@example.com")
    XCTAssertTrue(element("support.version", in: app).label.hasPrefix("Version "))
    picture(of: app, "support")
    try AccessibilityAudit.run(on: app, overSheet: true)
    app.buttons["support.close"].firstMatch.tap()
    XCTAssertTrue(
      element("support.privacyMessage", in: app).waitForNonExistence(timeout: 30))
  }

  /// Off at first; what would be added to the email is on screen before it is opened.
  @MainActor
  func testCountsAreAddedOnlyWhenChosen() throws {
    let page = "<!DOCTYPE html><html><head><title>Cell</title></head><body>A</body></html>"
    let app = launch(
      ["-UITestContacts", "-UITestImportHTML", Data(page.utf8).base64EncodedString()],
      language: "en", locale: "en_US")
    XCTAssertTrue(app.buttons["reader.more"].firstMatch.waitForExistence(timeout: 60))
    let back = app.navigationBars.buttons.element(boundBy: 0)
    if !app.buttons["library.more"].firstMatch.isHittable { back.tap() }
    openSupport(in: app)

    let include = app.switches["support.includeCounts"].firstMatch
    XCTAssertTrue(include.waitForExistence(timeout: 30))
    for _ in 0..<4 where !include.isHittable { app.swipeUp() }
    XCTAssertEqual(include.value as? String, "0", "nothing is added by itself")
    XCTAssertFalse(element("support.counts", in: app).exists)
    // The switch itself: a tap on a wide row lands on its text.
    include.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    let counts = element("support.counts", in: app)
    XCTAssertTrue(counts.waitForExistence(timeout: 30))
    XCTAssertTrue(counts.label.contains("addedPasted: 1"), counts.label)
    picture(of: app, "support-counts")
    try AccessibilityAudit.run(on: app, overSheet: true)
  }

  @MainActor
  func testLicensesOfCarriedLibraries() throws {
    let app = launch([], language: "en", locale: "en_US")
    openSupport(in: app)
    let licenses = element("support.licenses", in: app)
    for _ in 0..<4 where !licenses.isHittable { app.swipeUp() }
    licenses.tap()
    XCTAssertTrue(app.staticTexts["Chart.js"].waitForExistence(timeout: 30))
    picture(of: app, "licenses")
    try AccessibilityAudit.run(on: app, overSheet: true)
  }

  /// An address that is not set must not leave a row that does nothing.
  @MainActor
  func testMissingAddressesLeaveNoEmptyRows() throws {
    let app = launch(["-UITestNoContacts"], language: "en", locale: "en_US")
    openSupport(in: app)
    XCTAssertFalse(element("support.privacyPolicy", in: app).exists)
    XCTAssertFalse(element("support.sendFeedback", in: app).exists)
    XCTAssertFalse(element("support.address", in: app).exists)
  }

  @MainActor
  private func openSupport(in app: XCUIApplication) {
    let more = app.buttons["library.more"].firstMatch
    XCTAssertTrue(more.waitForExistence(timeout: 30))
    more.tap()
    let item = app.buttons["library.menuSupport"]
    XCTAssertTrue(item.waitForExistence(timeout: 30))
    item.tap()
    XCTAssertTrue(element("support.privacyMessage", in: app).waitForExistence(timeout: 30))
  }

  @MainActor
  private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: id).firstMatch
  }
}
