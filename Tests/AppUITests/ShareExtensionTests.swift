import XCTest

/// The way a friend's note comes in: another app's share sheet, this app's extension, then
/// the library. Needs the build to be signed for the simulator (`test_iphone.sh`), because
/// the extension and the app meet in the App Group folder. WhatsApp itself is tried by hand.
final class ShareExtensionTests: XCTestCase {
  @MainActor
  func testSharedNoteReachesTheRealLibrary() throws {
    let title = "Shared \(Int.random(in: 1000...9999))"
    let app = XCUIApplication()
    let html =
      "<!DOCTYPE html><html><head><title>\(title)</title></head><body><p>From a friend</p></body></html>"
    app.launchArguments += english + ["-UITestInMemory"]
    app.launchArguments += ["-UITestImportHTML", Data(html.utf8).base64EncodedString()]
    app.launch()
    XCTAssertTrue(app.webViews.staticTexts["From a friend"].waitForExistence(timeout: 60))

    app.buttons["reader.share"].tap()
    let sheet = app.otherElements["ActivityListView"].firstMatch
    XCTAssertTrue(sheet.waitForExistence(timeout: 30))
    let ours = sheet.cells["Noteviewer"].firstMatch
    XCTAssertTrue(ours.waitForExistence(timeout: 30), "offered for an HTML file")
    picture(of: app, "share-offered")
    ours.tap()

    // The extension's screen is a process of its own, shown inside the app.
    let saved = app.descendants(matching: .any)["share.saved"].firstMatch
    let isSaved = saved.waitForExistence(timeout: 60)
    picture(of: app, "share-saved")
    if !isSaved, app.buttons["share.retry"].exists {
      // Tells a file that comes late from one that never comes.
      app.buttons["share.retry"].tap()
      let isSavedNow = saved.waitForExistence(timeout: 30)
      picture(of: app, "share-tried-again")
      XCTFail("not saved at once; after Try Again: \(isSavedNow)")
    }
    XCTAssertTrue(isSaved, "saved for the app")
    app.buttons["Done"].firstMatch.tap()

    // The real library, which the extension wrote for; the first launch used another one.
    app.terminate()
    app.launchArguments = english + ["-welcomeWasAsked", "YES"]
    app.launch()
    let row = app.cells.staticTexts[title].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 60), "the note is in the library")
    row.tap()
    XCTAssertTrue(app.webViews.staticTexts["From a friend"].waitForExistence(timeout: 60))
    picture(of: app, "share-in-library")
  }

  private let english = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]

  @MainActor
  private func picture(of app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
