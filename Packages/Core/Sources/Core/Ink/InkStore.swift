import Foundation

/// File operations `InkStore` needs; tests replace them to simulate full disks.
public struct InkFileSystem: Sendable {
  public var write: @Sendable (Data, URL) throws -> Void
  public var read: @Sendable (URL) throws -> Data
  public var remove: @Sendable (URL) throws -> Void
  public var list: @Sendable (URL) throws -> [String]
  /// Whether a file exists. Only a missing manifest means "no working copy yet"; any
  /// other read failure is an error, never a reason to start over.
  public var exists: @Sendable (URL) -> Bool

  public init(
    write: @escaping @Sendable (Data, URL) throws -> Void,
    read: @escaping @Sendable (URL) throws -> Data,
    remove: @escaping @Sendable (URL) throws -> Void,
    list: @escaping @Sendable (URL) throws -> [String],
    exists: @escaping @Sendable (URL) -> Bool
  ) {
    self.write = write
    self.read = read
    self.remove = remove
    self.list = list
    self.exists = exists
  }

  /// Atomic writes (temporary file + rename), creating the directory when needed.
  public static let live = InkFileSystem(
    write: { data, url in
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: url, options: .atomic)
    },
    read: { url in try Data(contentsOf: url) },
    remove: { url in try FileManager.default.removeItem(at: url) },
    list: { url in
      (try? FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false)))
        ?? []
    },
    exists: { url in FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
  )
}

/// Ink for one note, in the note's own directory (`<note>/ink/`), so notes with the
/// same title never share ink and deleting the note deletes its ink.
///
/// Every save writes a new revision file, then switches `manifest.json` to it, then
/// removes the previous file. A failure at any step leaves the manifest pointing at
/// the last good revision. Saves name the revision they started from; an older base
/// is rejected (`staleRevision`) so a stale window cannot erase newer strokes.
public actor InkStore {
  static let manifestName = "manifest.json"
  static let recoveredDirectoryName = "recovered"

  private let directory: URL
  private let fileSystem: InkFileSystem
  private let isBlank: @Sendable (Data) -> Bool
  private let isReadable: @Sendable (Data) -> Bool
  private let noteExists: @Sendable () -> Bool

  /// Core does not know the drawing format, so the app tells:
  /// - Parameters:
  ///   - isBlank: a drawing with nothing on it (everything erased).
  ///   - isReadable: a drawing that can be shown; a damaged recovered copy is not restored.
  ///   - noteExists: false once the note was deleted (from another window). A working copy
  ///     made then would bring back a folder with ink and no note.
  public init(
    directory: URL, fileSystem: InkFileSystem = .live,
    isBlank: @escaping @Sendable (Data) -> Bool = { $0.isEmpty },
    isReadable: @escaping @Sendable (Data) -> Bool = { _ in true },
    noteExists: @escaping @Sendable () -> Bool = { true }
  ) {
    self.directory = directory
    self.fileSystem = fileSystem
    self.isBlank = isBlank
    self.isReadable = isReadable
    self.noteExists = noteExists
  }

  // MARK: - Working copy

  /// The note's working copy, or nil before the user first chose to write on it.
  public func workingCopy() throws(InkStoreError) -> InkWorkingCopy? {
    try manifest()?.workingCopy
  }

  /// Where the working copy's fixed-layout document (PDF) is stored.
  public nonisolated func documentURL(for copy: InkWorkingCopy) -> URL {
    directory.appending(path: "\(copy.id.uuidString).pdf")
  }

  /// Returns the existing working copy, or stores `document` as a new one. An existing
  /// copy is never replaced: its ink is positioned on its pages. A manifest that exists
  /// but cannot be read throws `unreadable` and is left untouched.
  public func openOrCreateWorkingCopy(
    noteID: UUID, document: Data, pageCount: Int, pageSize: InkSize, now: Date = .now
  ) throws(InkStoreError) -> InkWorkingCopy {
    if let existing = try manifest()?.workingCopy {
      guard existing.noteID == noteID else { throw .wrongPage }
      return existing
    }
    guard pageCount > 0, !document.isEmpty, noteExists() else { throw .writeFailed }
    let copy = InkWorkingCopy(
      id: UUID(), noteID: noteID, pageCount: pageCount, pageSize: pageSize, createdAt: now)
    do {
      try fileSystem.write(document, documentURL(for: copy))
    } catch {
      throw .writeFailed
    }
    let manifest = InkManifest(format: InkManifest.currentFormat, workingCopy: copy, pages: [:])
    do {
      try write(manifest)
    } catch {
      try? fileSystem.remove(documentURL(for: copy))
      throw error
    }
    return copy
  }

  // MARK: - Drawings

  /// The latest saved drawing of a page, or nil if nothing was drawn there yet.
  public func drawing(for page: InkPageID) throws(InkStoreError) -> InkPageSnapshot? {
    let manifest = try requireManifest(for: page)
    guard let entry = manifest.pages[String(page.pageIndex)] else { return nil }
    do {
      let data = try fileSystem.read(directory.appending(path: entry.file))
      return InkPageSnapshot(drawing: data, revision: entry.revision)
    } catch {
      throw .unreadable
    }
  }

  /// All saved drawings of the working copy, by page index.
  public func drawings(of copy: InkWorkingCopy) throws(InkStoreError) -> [Int: InkPageSnapshot] {
    var result: [Int: InkPageSnapshot] = [:]
    for index in 0..<copy.pageCount {
      if let snapshot = try drawing(for: copy.pageID(index)) { result[index] = snapshot }
    }
    return result
  }

  /// Pages with writing on them, the page written last at the end. Empty for a note
  /// without a working copy, or with one nothing is left on.
  public func writtenPages() throws(InkStoreError) -> [Int] {
    guard let manifest = try manifest() else { return [] }
    var written: [(order: Int, page: Int)] = []
    for (key, entry) in manifest.pages {
      guard let page = Int(key), entry.writtenOrder != 0 else { continue }
      if entry.writtenOrder == nil,
        let drawing = try? fileSystem.read(directory.appending(path: entry.file)),
        isBlank(drawing)
      {
        continue
      }
      written.append((entry.writtenOrder ?? 0, page))
    }
    return written.sorted { ($0.order, $0.page) < ($1.order, $1.page) }.map(\.page)
  }

  /// Saves a page's drawing on top of `baseRevision` (0 for a page never saved) and
  /// returns the new revision.
  @discardableResult
  public func save(
    _ drawing: Data, for page: InkPageID, baseRevision: Int
  ) throws(InkStoreError) -> Int {
    var manifest = try requireManifest(for: page)
    let key = String(page.pageIndex)
    let current = manifest.pages[key]?.revision ?? 0
    guard current == baseRevision else { throw .staleRevision(current: current) }

    let revision = current + 1
    let file = "\(page.workingCopyID.uuidString)-p\(page.pageIndex)-r\(revision).drawing"
    let fileURL = directory.appending(path: file)
    do {
      try fileSystem.write(drawing, fileURL)
    } catch {
      throw .writeFailed
    }

    let previous = manifest.pages[key]?.file
    let newest = manifest.pages.values.compactMap(\.writtenOrder).max() ?? 0
    manifest.pages[key] = InkManifest.Page(
      revision: revision, file: file, writtenOrder: isBlank(drawing) ? 0 : newest + 1)
    do {
      try write(manifest)
    } catch {
      try? fileSystem.remove(fileURL)
      throw error
    }
    if let previous { try? fileSystem.remove(directory.appending(path: previous)) }
    return revision
  }

  /// Removes revision files the manifest no longer points at (left by a crash between
  /// writing a revision and switching the manifest).
  public func removeUnreferencedFiles() throws(InkStoreError) {
    guard let manifest = try manifest() else { return }
    let referenced = Set(manifest.pages.values.map(\.file))
    let names = (try? fileSystem.list(directory)) ?? []
    for name in names where name.hasSuffix(".drawing") && !referenced.contains(name) {
      try? fileSystem.remove(directory.appending(path: name))
    }
  }

  // MARK: - Recovered drawings

  /// Keeps a drawing that could not stay as the page's revision (a conflict, or the
  /// drawing replaced by a restore), so nothing the user wrote is lost. Survives
  /// relaunching the app; listed by `recoveredCopies(for:)`.
  @discardableResult
  public func keepRecovered(
    _ drawing: Data, for page: InkPageID, at date: Date = .now
  ) throws(InkStoreError) -> InkRecoveredCopy {
    _ = try requireManifest(for: page)
    var milliseconds = Int64((date.timeIntervalSince1970 * 1000).rounded())
    if let newest = recoveredCopies(for: page).last {
      milliseconds = max(milliseconds, newest.milliseconds + 1)
    }
    let copy = InkRecoveredCopy(page: page, milliseconds: milliseconds)
    do {
      try fileSystem.write(drawing, recoveredFolder.appending(path: copy.fileName))
    } catch {
      throw .writeFailed
    }
    return copy
  }

  /// Copies kept for a page, oldest first. Reads names only; `recoveredDrawing(_:)`
  /// reads one.
  public func recoveredCopies(for page: InkPageID) -> [InkRecoveredCopy] {
    ((try? fileSystem.list(recoveredFolder)) ?? [])
      .compactMap { InkRecoveredCopy(fileName: $0, noteID: page.noteID) }
      .filter { $0.page == page }
      .sorted { ($0.createdAt, $0.fileName) < ($1.createdAt, $1.fileName) }
  }

  /// Pages of the working copy that have at least one recovered copy.
  public func pagesWithRecoveredCopies(of copy: InkWorkingCopy) -> Set<Int> {
    let pages = ((try? fileSystem.list(recoveredFolder)) ?? [])
      .compactMap { InkRecoveredCopy(fileName: $0, noteID: copy.noteID) }
      .filter {
        $0.page.workingCopyID == copy.id && (0..<copy.pageCount).contains($0.page.pageIndex)
      }
      .map(\.page.pageIndex)
    return Set(pages)
  }

  public func recoveredDrawing(_ copy: InkRecoveredCopy) throws(InkStoreError) -> Data {
    let drawing: Data
    do {
      drawing = try fileSystem.read(recoveredFolder.appending(path: copy.fileName))
    } catch {
      throw .unreadable
    }
    guard isReadable(drawing) else { throw .unreadable }
    return drawing
  }

  public func removeRecovered(_ copy: InkRecoveredCopy) throws(InkStoreError) {
    do {
      try fileSystem.remove(recoveredFolder.appending(path: copy.fileName))
    } catch {
      throw .writeFailed
    }
  }

  /// Drawings kept by `keepRecovered` for a page, oldest first.
  public func recoveredDrawings(for page: InkPageID) throws(InkStoreError) -> [Data] {
    var drawings: [Data] = []
    for copy in recoveredCopies(for: page) { drawings.append(try recoveredDrawing(copy)) }
    return drawings
  }

  private var recoveredFolder: URL { directory.appending(path: Self.recoveredDirectoryName) }

  // MARK: - Manifest

  private func manifest() throws(InkStoreError) -> InkManifest? {
    let url = directory.appending(path: Self.manifestName)
    guard fileSystem.exists(url) else { return nil }
    let data: Data
    do {
      data = try fileSystem.read(url)
    } catch {
      throw .unreadable
    }
    do {
      let decoder = JSONDecoder()
      return try decoder.decode(InkManifest.self, from: data)
    } catch {
      throw .unreadable
    }
  }

  private func requireManifest(for page: InkPageID) throws(InkStoreError) -> InkManifest {
    guard let manifest = try manifest() else { throw .noWorkingCopy }
    let copy = manifest.workingCopy
    guard page.noteID == copy.noteID, page.workingCopyID == copy.id,
      (0..<copy.pageCount).contains(page.pageIndex)
    else { throw .wrongPage }
    return manifest
  }

  private func write(_ manifest: InkManifest) throws(InkStoreError) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    do {
      try fileSystem.write(
        try encoder.encode(manifest), directory.appending(path: Self.manifestName))
    } catch {
      throw .writeFailed
    }
  }
}
