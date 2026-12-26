import Foundation
import Persistence

/// UI tests only: `-UITestWaitingShares` puts a shared note into the inbox whose hand-over is
/// damaged, so the library says that a note is waiting. It is whole again after a few seconds,
/// so Try Again brings the note in. Does nothing in normal use.
@MainActor
enum UITestInbox {
  static func make() -> InboxService? {
    guard UITestSupport.hasWaitingShare else { return nil }
    let inbox = InboxService(
      root: FileManager.default.temporaryDirectory
        .appending(path: "UITestInbox-\(UUID().uuidString)", directoryHint: .isDirectory))
    let html =
      "<!DOCTYPE html><html><head><title>Waiting Lesson</title></head><body>x</body></html>"
    do {
      let id = try inbox.deliver(Data(html.utf8), kind: .file, filename: "lesson.html")
      let info = inbox.root.appending(path: "\(id.uuidString).ready/info.json")
      let whole = try Data(contentsOf: info)
      try Data("{".utf8).write(to: info)
      Task {
        try? await Task.sleep(for: .seconds(15))
        try? whole.write(to: info)
      }
    } catch {
      return nil
    }
    return inbox
  }
}
