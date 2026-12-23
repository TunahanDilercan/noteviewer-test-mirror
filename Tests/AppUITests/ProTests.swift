import XCTest

/// Pro entry points in a Debug build (PRO_STORE_ENABLED = YES, nothing purchased).
/// The local StoreKit purchase itself is covered by `ProStoreTests` (SKTestSession);
/// UI tests do not load the scheme's StoreKit configuration.
final class ProTests: XCTestCase {
  private static let note = """
    <!DOCTYPE html><html><head><title>Pro Probe</title></head><body><p>Pro probe note</p>
    </body></html>
    """

  /// Export as PDF without Pro opens the Pro screen instead of exporting.
  @MainActor
  func testPDFExportWithoutProOpensProScreen() throws {
    let app = launch()
    XCTAssertTrue(app.webViews.staticTexts["Pro probe note"].waitForExistence(timeout: 30))

    app.buttons["reader.more"].firstMatch.tap()
    let export = app.buttons["Export as PDF"]
    XCTAssertTrue(export.waitForExistence(timeout: 30))
    export.tap()

    XCTAssertTrue(app.navigationBars["Pro"].waitForExistence(timeout: 30))
    XCTAssertTrue(app.staticTexts["Export notes as PDF"].exists)
    XCTAssertTrue(app.staticTexts["pro.staysFree"].exists, "says what stays free")
    // What was tapped comes first.
    XCTAssertLessThan(
      app.staticTexts["Export notes as PDF"].frame.minY,
      app.staticTexts["Unlimited folders"].frame.minY)
    XCTAssertTrue(app.buttons["pro.restore"].exists)
    // UI tests run without the StoreKit file: the screen must explain that Pro is
    // unavailable instead of showing an empty purchase control.
    XCTAssertTrue(app.staticTexts["pro.unavailable"].waitForExistence(timeout: 30))
    try AccessibilityAudit.run(on: app, overSheet: true)
  }

  /// The Pro screen with double-length strings (long translations) stays readable.
  @MainActor
  func testProScreenWithLongStringsPassesAudit() throws {
    let app = launch(extra: ["-NSDoubleLocalizedStrings", "YES"])
    XCTAssertTrue(app.webViews.staticTexts["Pro probe note"].waitForExistence(timeout: 30))
    app.buttons.matching(identifier: "reader.more").firstMatch.tap()
    app.buttons.matching(identifier: "reader.exportPDF").firstMatch.tap()
    XCTAssertTrue(app.buttons["pro.restore"].waitForExistence(timeout: 30))
    try AccessibilityAudit.run(on: app, overSheet: true)
  }

  /// A free user's fourth folder opens the Pro screen; existing folders keep working.
  @MainActor
  func testFourthFolderOpensProScreen() throws {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-UITestSeedFolders", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()

    // In the list: an iPad also names the last note beside it.
    let row = app.cells.staticTexts["Unfiled Note"]
    XCTAssertTrue(row.waitForExistence(timeout: 30))
    row.press(forDuration: 1.2)
    let move = app.buttons["Move to Folder…"]
    XCTAssertTrue(move.waitForExistence(timeout: 30))
    move.tap()

    let name = app.textFields["folder.name"]
    XCTAssertTrue(name.waitForExistence(timeout: 30))
    name.tap()
    name.typeText("D")
    app.buttons["folder.create"].tap()
    XCTAssertTrue(app.buttons["pro.restore"].waitForExistence(timeout: 30), "Pro screen")
  }

  @MainActor
  private func launch(extra: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory",
      "-UITestImportHTML", Data(Self.note.utf8).base64EncodedString(),
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launchArguments += extra
    app.launch()
    return app
  }
}
