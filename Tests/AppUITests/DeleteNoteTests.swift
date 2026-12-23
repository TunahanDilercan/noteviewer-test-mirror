import XCTest

/// Deleting a note cannot be undone, so nothing is deleted before the user confirms.
final class DeleteNoteTests: XCTestCase {
  @MainActor
  func testDeleteAsksFirst() throws {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-UITestSeedFolders", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let row = app.staticTexts["Unfiled Note"]
    XCTAssertTrue(row.waitForExistence(timeout: 30))

    // Swipe action, then Cancel: the row is still there.
    row.swipeLeft()
    let swipeDelete = app.buttons["Delete"].firstMatch
    XCTAssertTrue(swipeDelete.waitForExistence(timeout: 30))
    swipeDelete.tap()
    let alert = app.alerts["Delete “Unfiled Note”?"]
    XCTAssertTrue(alert.waitForExistence(timeout: 30))
    alert.buttons["Cancel"].tap()
    XCTAssertTrue(alert.waitForNonExistence(timeout: 30))
    XCTAssertTrue(row.exists)

    // Context menu, then Delete: only this row is gone.
    row.press(forDuration: 1.2)
    let menuDelete = app.buttons["Delete"].firstMatch
    XCTAssertTrue(menuDelete.waitForExistence(timeout: 30))
    menuDelete.tap()
    XCTAssertTrue(alert.waitForExistence(timeout: 30))
    alert.buttons["Delete"].tap()
    XCTAssertTrue(row.waitForNonExistence(timeout: 30))
    XCTAssertTrue(app.staticTexts["Folder A Note"].exists)
  }
}
