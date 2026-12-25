import Core
import Foundation

/// Handwriting as a whole, for backups. Core's `InkStore` reads and writes single pages.
extension NoteFileStore {
  private static let inkManifest = "manifest.json"
  private static let readAttempts = 5

  /// Whether the note has a page to write on, with or without strokes.
  func hasInk(id: UUID) -> Bool {
    let manifest = inkDirectory(for: id).appending(path: Self.inkManifest)
    // Anything that is there counts, also what cannot be read.
    return Self.entry(at: manifest) != .absent
  }

  /// Every ink file by its place in the ink folder; empty for a note nobody wrote on.
  ///
  /// The ink is not behind the storage lock: a stroke can be saved meanwhile, which
  /// switches the manifest to a new file and removes the old one. Then it is read again.
  func ink(id: UUID) throws -> [String: Data] {
    guard hasInk(id: id) else { return [:] }
    let folder = inkDirectory(for: id)
    let manifest = folder.appending(path: Self.inkManifest)
    for attempt in 1...Self.readAttempts {
      do {
        let before = try Data(contentsOf: manifest)
        let found = try Self.readInk(in: folder)
        if found[Self.inkManifest] == before, try Data(contentsOf: manifest) == before {
          return found
        }
      } catch  where attempt < Self.readAttempts {
        continue
      }
    }
    throw CocoaError(.fileReadUnknown)
  }

  private static func readInk(in folder: URL) throws -> [String: Data] {
    var found: [String: Data] = [:]
    let names = try FileManager.default.subpathsOfDirectory(
      atPath: folder.path(percentEncoded: false))
    for name in names where BackupPath.isInkFile(name) {
      found[name] = try Data(contentsOf: folder.appending(path: name))
    }
    return found
  }

  /// Puts handwriting into a note that has none, in one step. A page to write on that is
  /// still blank makes way for it.
  func addInk(_ ink: [String: Data], to id: UUID) throws {
    let staging = stagingRoot.appending(path: "\(id.uuidString)-ink", directoryHint: .isDirectory)
    try? FileManager.default.removeItem(at: staging)
    try Self.write(ink, to: staging)
    let place = inkDirectory(for: id)
    guard Self.entry(at: place) != .absent else {
      return try FileManager.default.moveItem(at: staging, to: place)
    }
    let aside = staging.appendingPathExtension("before")
    try? FileManager.default.removeItem(at: aside)
    try FileManager.default.moveItem(at: place, to: aside)
    do {
      // Looked at once more where nobody can write any longer: a stroke may just have
      // been saved.
      guard InkArchive.isBlank(try Self.readInk(in: aside)) else {
        throw CocoaError(.fileWriteFileExists)
      }
      try FileManager.default.moveItem(at: staging, to: place)
    } catch {
      try FileManager.default.moveItem(at: aside, to: place)
      throw error
    }
    try? FileManager.default.removeItem(at: aside)
  }

  static func write(_ ink: [String: Data], to folder: URL) throws {
    for (name, data) in ink {
      guard BackupPath.isInkFile(name) else { throw CocoaError(.fileWriteInvalidFileName) }
      let url = folder.appending(path: name)
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: url, options: .atomic)
    }
  }
}
