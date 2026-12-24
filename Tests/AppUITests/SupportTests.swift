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
