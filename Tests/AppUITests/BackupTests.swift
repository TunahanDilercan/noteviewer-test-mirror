import XCTest

/// Backup: a file is made and offered, and restoring it says what happened.
final class BackupTests: ScreenTourCase {
  @MainActor
  func testBackUpAndRestore() throws {
    let app = launch(
      ["-UITestSeedFolders", "-UITestLatestBackup"], language: "en", locale: "en_US")
    let more = app.buttons["library.more"].firstMatch
    XCTAssertTrue(more.waitForExistence(timeout: 30))
    more.tap()
    let item = app.buttons["library.menuBackup"]
    XCTAssertTrue(item.waitForExistence(timeout: 30))
    item.tap()

    let make = app.buttons["backup.make"].firstMatch
    XCTAssertTrue(make.waitForExistence(timeout: 30))
    picture(of: app, "backup")
    try AccessibilityAudit.run(on: app, overSheet: true)
    make.tap()
    let share = app.otherElements["ActivityListView"].firstMatch
    XCTAssertTrue(share.waitForExistence(timeout: 60), "the file is offered to share or save")
    picture(of: app, "backup-share")
    closeShareSheet(share, in: app)

    let restore = app.buttons["backup.restore"].firstMatch
    XCTAssertTrue(restore.waitForExistence(timeout: 30))
    restore.tap()
    let outcome = app.descendants(matching: .any)
      .matching(identifier: "backup.outcome").firstMatch
    XCTAssertTrue(outcome.waitForExistence(timeout: 60))
    XCTAssertTrue(outcome.label.contains("Notes added: 0"), outcome.label)
    XCTAssertTrue(outcome.label.contains("Already here:"), outcome.label)
    picture(of: app, "backup-restored")
    try AccessibilityAudit.run(on: app, overSheet: true)
  }

  @MainActor
  private func closeShareSheet(_ share: XCUIElement, in app: XCUIApplication) {
    let close = share.buttons["header.closeButton"].firstMatch
    if close.waitForExistence(timeout: 5) {
      close.tap()
    } else {
      // On iPad it is a popover or a sheet without the button: tap beside it.
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.05)).tap()
    }
    XCTAssertTrue(share.waitForNonExistence(timeout: 30))
  }
}
