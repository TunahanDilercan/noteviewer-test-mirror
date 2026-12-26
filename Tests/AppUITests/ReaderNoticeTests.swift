import XCTest

/// What the reader says and offers when something happens to a note: its page's process
/// ended, or a reminder was set for it.
final class ReaderNoticeTests: XCTestCase {
  private static let note = """
    <!DOCTYPE html><html><head><title>Care Probe</title></head><body><p>Care probe note</p>
    </body></html>
    """

  /// The system ends a page's process when memory runs out. The note is fine, and Reload
  /// brings it back.
  @MainActor
  func testPageComesBackAfterItsProcessEnded() throws {
    let app = launch(extra: ["-UITestCrashPage"])
    let reload = app.buttons["reader.crash.reload"]
    XCTAssertTrue(reload.waitForExistence(timeout: 60), "says that the page stopped")
    picture(of: app, "page-stopped")
    reload.tap()
    XCTAssertTrue(reload.waitForNonExistence(timeout: 30))
    XCTAssertTrue(app.webViews.staticTexts["Care probe note"].waitForExistence(timeout: 30))
  }

  /// The system asks for permission with the first reminder; the menu then says when it
  /// comes and can remove it.
  @MainActor
  func testReminderIsSetAndRemoved() throws {
    let app = launch()
    XCTAssertTrue(app.webViews.staticTexts["Care probe note"].waitForExistence(timeout: 60))
    openReminders(in: app)
    tomorrow(in: app).tap()
    let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
    if allow.waitForExistence(timeout: 15) { allow.tap() }

    let remove = app.removeReminderButton
    openReminders(in: app)
    XCTAssertTrue(remove.waitForExistence(timeout: 15), "the reminder is set")
    picture(of: app, "reminder-set")
    remove.tap()
    openReminders(in: app)
    XCTAssertTrue(tomorrow(in: app).waitForExistence(timeout: 15))
    XCTAssertFalse(remove.exists, "the reminder is gone")
  }

  /// Without the permission nothing is set, and the app says where to change that.
  @MainActor
  func testRefusedReminderLeadsToTheSettings() throws {
    let app = launch(extra: ["-UITestRemindersOff"])
    XCTAssertTrue(app.webViews.staticTexts["Care probe note"].waitForExistence(timeout: 60))
    openReminders(in: app)
    tomorrow(in: app).tap()
    let alert = app.alerts.firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout: 30), "says that notifications are off")
    XCTAssertEqual(alert.buttons.count, 2, "the settings, or not now")
    picture(of: app, "reminder-refused")
    alert.buttons["Cancel"].tap()
    XCTAssertTrue(alert.waitForNonExistence(timeout: 15))
    openReminders(in: app)
    XCTAssertFalse(app.removeReminderButton.exists, "nothing was set")
  }

  /// The number is that of days (`ReviewDelay`).
  @MainActor
  private func tomorrow(in app: XCUIApplication) -> XCUIElement {
    app.menuButton("reader.remind.1", label: "Tomorrow")
  }

  @MainActor
  private func openReminders(in app: XCUIApplication) {
    let menu = app.buttons["reader.more"].firstMatch
    XCTAssertTrue(menu.waitForExistence(timeout: 30))
    menu.tap()
    let reminders = app.remindersButton
    XCTAssertTrue(reminders.waitForExistence(timeout: 15))
    reminders.tap()
    XCTAssertTrue(tomorrow(in: app).waitForExistence(timeout: 15))
  }

  @MainActor
  private func launch(extra: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-UITestImportHTML", Data(Self.note.utf8).base64EncodedString(),
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launchArguments += extra
    app.launch()
    return app
  }

  @MainActor
  private func picture(of app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
