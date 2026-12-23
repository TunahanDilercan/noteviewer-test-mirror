import XCTest

/// The persistent library cannot be opened (`-UITestStoreFailsOnce`, as a full or
/// damaged store would): the app says so and offers Try Again instead of opening a
/// throwaway library. Meanwhile a real HTML file is opened in the app
/// (`-UITestOpenFile`, handed over like "Open in") and a note is pasted
/// (`-UITestImportHTML`). Neither is imported anywhere; after Try Again the existing
/// notes are there and each new note is in the library exactly once.
final class LibraryUnavailableTests: XCTestCase {
  private static let pastedTitle = "Arrived While Closed"
  private static let fileTitle = "Opened While Closed"

  private static func page(_ title: String) -> String {
    """
    <!DOCTYPE html><html><head><title>\(title)</title></head>
    <body><p>\(title) body</p></body></html>
    """
  }

  @MainActor
  func testUnavailableLibraryOffersTryAgainAndKeepsNotes() throws {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-UITestStoreFailsOnce", "-UITestSeedFolders",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UITestImportHTML", Data(Self.page(Self.pastedTitle).utf8).base64EncodedString(),
      "-UITestOpenFile", Data(Self.page(Self.fileTitle).utf8).base64EncodedString(),
    ]
    app.launch()

    let unavailable = app.otherElements["storage.unavailable"]
    XCTAssertTrue(unavailable.waitForExistence(timeout: 30), "the failure is shown")
    XCTAssertFalse(app.buttons["library.add"].exists, "nothing can be added")
    XCTAssertFalse(app.webViews.firstMatch.exists, "no note was opened")

    app.buttons["storage.tryAgain"].tap()

    // Both imports select their note; on iPhone go back until the list is visible. The
    // list shows for a moment before the imported note covers it, so it counts only when
    // it is still there a little later.
    let library = app.buttons["library.add"]
    var bothListed = false
    let deadline = Date.now.addingTimeInterval(60)
    while Date.now < deadline {
      if library.exists, library.isHittable {
        let wasListed = bothListed
        bothListed = count(Self.fileTitle, in: app) >= 1 && count(Self.pastedTitle, in: app) >= 1
        if bothListed, wasListed { break }
        if bothListed { RunLoop.current.run(until: Date.now.addingTimeInterval(3)) }
      } else if UIDevice.current.userInterfaceIdiom != .pad,
        app.navigationBars.buttons.firstMatch.exists
      {
        bothListed = false
        app.navigationBars.buttons.element(boundBy: 0).tap()
      }
      RunLoop.current.run(until: Date.now.addingTimeInterval(0.5))
    }
    XCTAssertTrue(bothListed, "the opened file and the pasted note are in the library")
    XCTAssertFalse(unavailable.exists)
    XCTAssertTrue(app.staticTexts["Folder A Note"].exists, "the existing notes are back")
    XCTAssertEqual(count(Self.fileTitle, in: app), 1, "the opened file: exactly once")
    XCTAssertEqual(count(Self.pastedTitle, in: app), 1, "the pasted note: exactly once")
  }

  @MainActor
  private func count(_ title: String, in app: XCUIApplication) -> Int {
    app.cells.staticTexts.matching(NSPredicate(format: "label == %@", title)).count
  }
}
