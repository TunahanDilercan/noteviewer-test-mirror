import Foundation

/// One more ready-made note, only in builds for testers: `TRIAL_NOTES` in Config leaves the
/// files (samples/showcase, Turkish) out of the store build, and with them the menu.
struct TrialNote: Identifiable, Equatable, Sendable {
  /// The number its file name begins with, for example 3 in "03-turev.html".
  let id: UInt8
  let title: String
  let url: URL

  /// Stable, so the same note is not added twice.
  var deliveryID: UUID {
    UUID(
      uuid: (
        0x5A, 0x3D, 0x1E, 0x00, 0x7C, 0x0B, 0x4F, 0x5E,
        0x9A, 0x11, 0x5A, 0x3B, 0x1E, 0x00, 0x01, id
      ))
  }

  @concurrent
  static func all() async -> [TrialNote] {
    let files = Bundle.main.urls(forResourcesWithExtension: "html", subdirectory: nil) ?? []
    return files.compactMap(TrialNote.init(file:)).sorted { $0.id < $1.id }
  }

  init?(file url: URL) {
    guard let name = url.lastPathComponent.prefixMatch(of: /(\d\d)-/), let id = UInt8(name.1),
      let page = try? String(contentsOf: url, encoding: .utf8),
      let title = page.prefix(4096).firstMatch(of: /<title>([^<]+)<\/title>/)
    else { return nil }
    self.id = id
    self.title = String(title.1)
    self.url = url
  }
}
