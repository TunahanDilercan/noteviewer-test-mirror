import Foundation
import Persistence

/// Launch arguments used only by UI tests (always together with `-UITestInMemory`). The
/// store build reads none of them: it has no hidden switches (App Review 2.3.1).
enum UITestSupport {
  private static var arguments: [String] {
    #if DEBUG
    ProcessInfo.processInfo.arguments
    #else
    []
    #endif
  }

  static var isInMemory: Bool { arguments.contains("-UITestInMemory") }

  /// The first-launch questions stay away from UI tests that do not ask for them
  /// (`-UITestWelcome`).
  static var allowsWelcome: Bool { !isInMemory || arguments.contains("-UITestWelcome") }

  /// `-UITestDark`: dark appearance. Switching the simulator from a test had no effect.
  static var isDark: Bool { isInMemory && arguments.contains("-UITestDark") }

  /// Tips cover other controls, so tests see them only with `-UITestTips`.
  static var allowsTips: Bool { !isInMemory || arguments.contains("-UITestTips") }

  /// A test of the real library before it can have used the tip up for good.
  static var forgetsTips: Bool { arguments.contains("-UITestTips") }

  /// `-UITestShareFile`: Share Note hands over the address of a file, as most other apps do.
  /// `-UITestShareWords`: a text file that is no note, which the share extension refuses.
  static func sharedFile(original: URL) -> URL? {
    guard isInMemory else { return nil }
    if arguments.contains("-UITestShareFile") { return original }
    guard arguments.contains("-UITestShareWords") else { return nil }
    let words = FileManager.default.temporaryDirectory.appending(path: "Shopping.txt")
    try? Data("Milk, bread and two lemons".utf8).write(to: words)
    return words
  }

  /// `-UITestCrashPage`: the page's process seems to end (once) as soon as the page is there.
  @MainActor private static var crashesLeft =
    isInMemory && arguments.contains("-UITestCrashPage") ? 1 : 0

  @MainActor static func takeCrash() -> Bool {
    guard crashesLeft > 0 else { return false }
    crashesLeft -= 1
    return true
  }

  /// `-UITestContacts` and `-UITestNoContacts`: Privacy & Feedback with example addresses
  /// or with none, whatever this build is configured with. Nil outside these tests.
  static var contacts: (policy: String, address: String)? {
    guard isInMemory else { return nil }
    if arguments.contains("-UITestContacts") {
      return ("https://example.com/privacy", "help@example.com")
    }
    return arguments.contains("-UITestNoContacts") ? ("", "") : nil
  }

  /// `-UITestImportHTML <base64>`: a document to import on launch, so reader tests do
  /// not have to type HTML into the paste sheet.
  static var importHTML: String? {
    guard isInMemory,
      let index = arguments.firstIndex(of: "-UITestImportHTML"),
      arguments.indices.contains(index + 1),
      let data = Data(base64Encoded: arguments[index + 1])
    else { return nil }
    return String(decoding: data, as: UTF8.self)
  }

  /// `-UITestSeedFolders`: three notes in folders A, B, C plus one unfiled note, so the
  /// free folder limit can be reached from the UI.
  static var seededNotes: [NoteSummary] {
    guard isInMemory else { return [] }
    guard arguments.contains("-UITestSeedFolders") else { return listedNotes }
    return [
      NoteSummary(title: "Folder A Note", source: .paste, byteSize: 1, folder: "A"),
      NoteSummary(title: "Folder B Note", source: .paste, byteSize: 1, folder: "B"),
      NoteSummary(title: "Folder C Note", source: .paste, byteSize: 1, folder: "C"),
      NoteSummary(title: "Unfiled Note", source: .paste, byteSize: 1),
    ]
  }

  /// `-UITestSeedNotes <base64>`: a library to take pictures of, one note per line as
  /// "title|folder", added a few hours apart. The notes have no page to open.
  private static var listedNotes: [NoteSummary] {
    guard let index = arguments.firstIndex(of: "-UITestSeedNotes"),
      arguments.indices.contains(index + 1),
      let data = Data(base64Encoded: arguments[index + 1])
    else { return [] }
    let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
    return lines.enumerated().map { offset, line in
      let parts = line.split(separator: "|").map(String.init)
      return NoteSummary(
        title: parts.first ?? "", source: .paste, byteSize: 1,
        createdAt: .now.addingTimeInterval(-7_200 * Double(1 + offset * offset * 4)),
        isFavorite: offset == 1, folder: parts.count > 1 ? parts[1] : nil)
    }
  }

  /// `-UITestHandwriting`: the first page gets handwriting when writing starts
  /// (`UITestHandwriting`).
  static var writesByHand: Bool { isInMemory && arguments.contains("-UITestHandwriting") }

  /// `-UITestBreakRender`: deletes the imported note's render copy, so the reader's load
  /// failure and its Reload repair can be tested.
  static var breaksRender: Bool { isInMemory && arguments.contains("-UITestBreakRender") }

  /// `-UITestRecordOpenedLinks`: confirmed outside links are recorded, not opened
  /// (`ExternalLinkOpener`), so a test can check the system is asked exactly once.
  static var recordsOpenedLinks: Bool {
    isInMemory && arguments.contains("-UITestRecordOpenedLinks")
  }

  /// `-UITestSeedRecoveredInk`: when writing starts, page 1 of the working copy gets a
  /// recovered drawing (three strokes), as a conflict would leave it
  /// (`UITestInkSeed`), so "Recover Writing" can be tested on one simulator.
  static var seedsRecoveredInk: Bool {
    isInMemory && arguments.contains("-UITestSeedRecoveredInk")
  }

  /// `-UITestFullDisk`: the disk has no room for handwriting for a few seconds after the
  /// first stroke (`UITestInkSeed`), so the "not saved" bar and Try Again can be tested.
  static var fillsDisk: Bool { isInMemory && arguments.contains("-UITestFullDisk") }

  /// `-UITestOtherWindow`: another window has just written three strokes on page 1, so the
  /// first stroke made here meets them (`UITestInkSeed`).
  static var hasOtherWindow: Bool { isInMemory && arguments.contains("-UITestOtherWindow") }

  /// `-UITestWaitingShares`: a shared note that cannot be added yet (`UITestInbox`).
  static var hasWaitingShare: Bool { isInMemory && arguments.contains("-UITestWaitingShares") }

  /// `-UITestRemindersOff`: notifications are not allowed (`UITestReminders`).
  static var hasRemindersOff: Bool { isInMemory && arguments.contains("-UITestRemindersOff") }

  /// `-UITestStoreFailsOnce`: the first attempt to open the library fails, as a full or
  /// damaged store would; Try Again opens it.
  @MainActor private static var storeFailuresLeft =
    isInMemory && arguments.contains("-UITestStoreFailsOnce") ? 1 : 0

  /// True (once) when this attempt to open the library must fail.
  @MainActor static func takeStoreFailure() -> Bool {
    guard storeFailuresLeft > 0 else { return false }
    storeFailuresLeft -= 1
    return true
  }

  /// `-UITestHeart`: `-UITestHandwriting` draws on the heart note instead of the sample.
  static var writesOnHeart: Bool { arguments.contains("-UITestHeart") }

  /// `-UITestHideSidebar`: on iPad the note opened at launch gets the whole width.
  static var hidesSidebar: Bool { isInMemory && arguments.contains("-UITestHideSidebar") }

  @MainActor private static var hasOpenedFile = false

  /// `-UITestOpenFile <base64 HTML>`: a real HTML file, written to a temporary folder at
  /// launch and handed to the library (once) the way "Open in" hands one over, so a
  /// test can open a file while the library is unavailable.
  @MainActor static func takeOpenedFile() -> URL? {
    guard isInMemory, !hasOpenedFile, let data = openedFileContents else { return nil }
    hasOpenedFile = true
    let folder = FileManager.default.temporaryDirectory
      .appending(path: "UITestOpen-\(UUID().uuidString)", directoryHint: .isDirectory)
    let url = folder.appending(path: openedFileName + ".html")
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try data.write(to: url)
    } catch {
      return nil
    }
    return url
  }

  /// `-UITestOpenName <name>`: what the opened file is called.
  private static var openedFileName: String {
    guard let index = arguments.firstIndex(of: "-UITestOpenName"),
      arguments.indices.contains(index + 1)
    else { return "Opened Lesson" }
    return arguments[index + 1]
  }

  /// `-UITestOpenPath <path>` does the same with a file of the Mac the simulator runs on, for
  /// a note too big for an argument.
  private static var openedFileContents: Data? {
    if let index = arguments.firstIndex(of: "-UITestOpenFile"),
      arguments.indices.contains(index + 1)
    {
      return Data(base64Encoded: arguments[index + 1])
    }
    guard let index = arguments.firstIndex(of: "-UITestOpenPath"),
      arguments.indices.contains(index + 1)
    else { return nil }
    return try? Data(contentsOf: URL(filePath: arguments[index + 1]))
  }

  /// `-UITestSlowRestore`: the reader waits 3 s before scrolling back to the saved
  /// place, so a test can leave before the restore finished.
  static var restoreDelay: Duration? {
    isInMemory && arguments.contains("-UITestSlowRestore") ? .seconds(3) : nil
  }

  /// `-UITestLatestBackup`: Restore takes the newest backup this launch made, instead of
  /// asking for a file in the system's picker, which a test cannot rely on.
  static func latestBackup() -> URL? {
    guard isInMemory, arguments.contains("-UITestLatestBackup") else { return nil }
    return PDFExportLocation.newest(withExtension: "zip")
  }
}
