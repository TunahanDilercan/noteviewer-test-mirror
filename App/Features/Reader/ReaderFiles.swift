import Foundation
import Persistence
import ReaderKit
import os

/// File work for the reader, kept off the main actor (docs/13 §2: no I/O on main).
enum ReaderRepair {
  @concurrent
  static func regenerateRender(
    files: NoteFileStore, id: UUID, encodings: [String.Encoding]
  )
    async throws
  {
    try files.regenerateRender(id: id, fallbackEncodings: encodings)
  }

  /// The render copy to serve. A copy made by an older app version is rebuilt from the
  /// original first, so notes imported earlier get today's sandbox prefix (e.g. the
  /// print rule for diagrams). If rebuilding fails, the older copy is still served. A
  /// missing copy is left to the reader's load failure and Reload.
  @concurrent
  static func currentRender(
    files: NoteFileStore, id: UUID, encodings: [String.Encoding]
  ) async -> URL {
    if files.isRenderStale(id: id) {
      do {
        try files.regenerateRender(id: id, fallbackEncodings: encodings)
      } catch {
        Logger.app.error("Render update failed: \(error.logCode, privacy: .public)")
      }
    }
    return files.renderURL(for: id)
  }

  /// What the reader's `note://` handler asks for a note's page.
  static func resolver(
    files: NoteFileStore, encodings: [String.Encoding]
  ) -> NoteSchemeHandler.Resolver {
    { id in await currentRender(files: files, id: id, encodings: encodings) }
  }
}

/// Where an exported PDF or a backup is written before the share sheet takes it.
enum PDFExportLocation {
  private static let prefix = "PDF-"
  /// This launch's exports share one folder, which its cleanup leaves alone.
  static let launch = UUID()

  /// A fresh folder per export, so two exports of notes with the same title never
  /// overwrite each other, while the file keeps its readable name.
  static func makeURL(
    filename: String, in base: URL = FileManager.default.temporaryDirectory
  )
    throws -> URL
  {
    let folder = base.appending(path: "\(prefix)\(launch.uuidString)", directoryHint: .isDirectory)
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    // Copies of the user's notes: what is written here cannot be opened while the device is
    // locked, but a write that has begun can end.
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.completeUnlessOpen])
    return folder.appending(path: filename)
  }

  /// The newest file of this launch, for UI tests.
  static func newest(withExtension type: String) -> URL? {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "\(prefix)\(launch.uuidString)")
    let found = FileManager.default.enumerator(
      at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
    func date(_ url: URL) -> Date {
      let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
      return values?.contentModificationDate ?? .distantPast
    }
    return found?.compactMap { $0 as? URL }.filter { $0.pathExtension == type }
      .max { date($0) < date($1) }
  }

  /// Removes the PDFs of earlier launches: copies of the user's notes that nothing needs
  /// any more. Not done when the share sheet closes, because the app the PDF went to may
  /// still be reading it.
  @concurrent
  static func removeOld(
    in base: URL = FileManager.default.temporaryDirectory, keeping current: UUID = launch
  ) async {
    let names = try? FileManager.default.contentsOfDirectory(
      atPath: base.path(percentEncoded: false))
    for name in names ?? [] where name.hasPrefix(prefix) {
      let launch = UUID(uuidString: String(name.dropFirst(prefix.count)))
      guard let launch, launch != current else { continue }
      try? FileManager.default.removeItem(at: base.appending(path: name))
    }
  }

  @concurrent
  static func write(_ data: Data, filename: String) async throws -> URL {
    guard !data.isEmpty else { throw PDFExportError.empty }
    let url = try makeURL(filename: filename)
    try data.write(to: url, options: .atomic)
    return url
  }
}

enum PDFExportError: Error {
  /// The renderer produced no data (no web view, or nothing laid out yet).
  case empty
}
