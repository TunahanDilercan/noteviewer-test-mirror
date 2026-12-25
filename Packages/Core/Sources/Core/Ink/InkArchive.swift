import Foundation

/// A note's handwriting as files, on its way into the app from a backup. The backup may be
/// damaged or made by someone else, and `InkStore` uses what the list of pages says as
/// file names and counts, so nothing is stored that the app could not have written itself.
public enum InkArchive {
  public static let manifestName = "manifest.json"
  private static let recoveredPrefix = "recovered/"

  /// The files to store for `target`, by their place in the note's ink folder. Nil when
  /// the handwriting is not whole or not `noteID`'s. Files nothing points at are left out.
  public static func checked(
    _ files: [String: Data], from noteID: UUID, for target: UUID
  ) -> [String: Data]? {
    guard let data = files[manifestName],
      let manifest = try? JSONDecoder().decode(InkManifest.self, from: data),
      isSound(manifest, noteID: noteID)
    else { return nil }
    let copy = manifest.workingCopy
    let document = "\(copy.id.uuidString).pdf"
    let drawings = manifest.pages.values.map(\.file)
    guard Set(drawings).count == drawings.count else { return nil }

    var checked: [String: Data] = [:]
    for name in drawings + [document] {
      guard isPlainName(name), let content = files[name], !content.isEmpty else { return nil }
      checked[name] = content
    }
    for (name, content) in files where name.hasPrefix(recoveredPrefix) {
      let fileName = String(name.dropFirst(recoveredPrefix.count))
      guard isPlainName(fileName),
        let kept = InkRecoveredCopy(fileName: fileName, noteID: noteID),
        times.contains(kept.createdAt) || kept.createdAt == .distantPast
      else { continue }
      checked[name] = content
    }
    checked[manifestName] = target == noteID ? data : moved(manifest, to: target)
    return checked[manifestName] == nil ? nil : checked
  }

  /// A page to write on was made, but nothing is written or kept aside.
  public static func isBlank(_ files: [String: Data]) -> Bool {
    guard !files.isEmpty else { return true }
    guard let data = files[manifestName],
      let manifest = try? JSONDecoder().decode(InkManifest.self, from: data)
    else { return false }
    return manifest.pages.values.allSatisfy { $0.writtenOrder == 0 }
      && !files.keys.contains { $0.hasPrefix(recoveredPrefix) }
  }

  private static let counts = 1...1_000_000_000
  private static let pageCounts = 1...10_000
  private static let lengths = 1.0...20_000.0
  /// 1970 to 2100: far enough from the numbers a date cannot be counted up from.
  private static let times =
    Date(timeIntervalSince1970: 0)...Date(timeIntervalSince1970: 4_102_444_800)

  private static func isSound(_ manifest: InkManifest, noteID: UUID) -> Bool {
    let copy = manifest.workingCopy
    guard manifest.format == InkManifest.currentFormat, copy.noteID == noteID,
      pageCounts.contains(copy.pageCount), lengths.contains(copy.pageSize.width),
      lengths.contains(copy.pageSize.height)
    else { return false }
    return manifest.pages.allSatisfy { key, page in
      guard let index = Int(key), String(index) == key, (0..<copy.pageCount).contains(index),
        counts.contains(page.revision), page.file.hasSuffix(".drawing")
      else { return false }
      return page.writtenOrder.map { $0 == 0 || counts.contains($0) } ?? true
    }
  }

  private static func isPlainName(_ name: String) -> Bool {
    name.wholeMatch(of: /[A-Za-z0-9-]+\.(?:drawing|pdf)/) != nil
  }

  private static func moved(_ manifest: InkManifest, to noteID: UUID) -> Data? {
    var manifest = manifest
    let copy = manifest.workingCopy
    manifest.workingCopy = InkWorkingCopy(
      id: copy.id, noteID: noteID, pageCount: copy.pageCount, pageSize: copy.pageSize,
      createdAt: copy.createdAt)
    return try? JSONEncoder().encode(manifest)
  }
}
