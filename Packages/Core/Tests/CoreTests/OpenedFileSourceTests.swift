import Foundation
import Testing

@testable import Core

@Suite("Opened file source")
struct OpenedFileSourceTests {
  private let root = FileManager.default.temporaryDirectory
    .appending(path: UUID().uuidString, directoryHint: .isDirectory)
  private let original = Data("Personal note".utf8)

  private var documents: URL {
    root.appending(path: "Documents", directoryHint: .isDirectory)
  }

  private var inbox: URL {
    documents.appending(path: "Inbox", directoryHint: .isDirectory)
  }

  @Test("Errors that cannot change reject an opened file, also one level down")
  func missingFilesAreRejected() {
    let errors = [
      NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileNoSuchFile.rawValue),
      NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileReadNoSuchFile.rawValue),
      NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileReadInvalidFileName.rawValue),
      NSError(domain: NSPOSIXErrorDomain, code: Int(POSIXErrorCode.ENOENT.rawValue)),
      NSError(
        domain: NSCocoaErrorDomain, code: CocoaError.Code.fileReadNoPermission.rawValue,
        userInfo: [
          NSUnderlyingErrorKey: NSError(
            domain: NSPOSIXErrorDomain, code: Int(POSIXErrorCode.EISDIR.rawValue))
        ]),
    ]

    for error in errors {
      #expect(OpenedFileSource.readFailure(error) == .rejected, "\(error.domain): \(error.code)")
    }
  }

  @Test("Permission and unknown errors are tried again")
  func uncertainReadFailuresAreRetried() {
    let errors = [
      NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileReadNoPermission.rawValue),
      NSError(domain: NSPOSIXErrorDomain, code: Int(POSIXErrorCode.EACCES.rawValue)),
      NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileReadUnknown.rawValue),
      NSError(domain: "UnrelatedErrorDomain", code: CocoaError.Code.fileReadNoSuchFile.rawValue),
      NSError(domain: "UnrelatedErrorDomain", code: Int(POSIXErrorCode.ENOENT.rawValue)),
    ]

    for error in errors {
      #expect(OpenedFileSource.readFailure(error) == .unreadable, "\(error.domain): \(error.code)")
    }
  }

  @Test("A real folder and a real missing file are given up at once")
  func realErrors() throws {
    defer { cleanup() }
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    for url in [inbox, inbox.appending(path: "gone.html")] {
      do {
        _ = try Data(contentsOf: url)
        Issue.record("\(url.lastPathComponent) was read")
      } catch {
        #expect(OpenedFileSource.readFailure(error) == .rejected, "\(error)")
      }
    }
  }

  @Test("Leftovers are the regular files directly in the Inbox")
  func leftovers() throws {
    defer { cleanup() }
    #expect(OpenedFileSource.leftovers(documentsDirectory: documents).isEmpty, "no Inbox yet")
    for name in ["b.html", "a.html", ".hidden", "Nested/c.html"] {
      try writeNote(at: inbox.appending(path: name))
    }
    try writeNote(at: documents.appending(path: "other.html"))
    let found = OpenedFileSource.leftovers(documentsDirectory: documents)
    #expect(found.map(\.lastPathComponent) == ["a.html", "b.html"])
  }

  @Test("Regular files in the app's Inbox can be removed after import")
  func ownInboxCopiesAreRemoved() throws {
    defer { cleanup() }
    let directCopy = inbox.appending(path: "note.html")
    let nestedCopy = inbox.appending(path: "Nested", directoryHint: .isDirectory)
      .appending(path: "note.html")
    try writeNote(at: directCopy)
    try writeNote(at: nestedCopy)

    OpenedFileSource.removeInboxCopy(at: directCopy, documentsDirectory: documents)
    OpenedFileSource.removeInboxCopy(at: nestedCopy, documentsDirectory: documents)

    #expect(!FileManager.default.fileExists(atPath: directCopy.path()))
    #expect(!FileManager.default.fileExists(atPath: nestedCopy.path()))
  }

  @Test("Other directories named Inbox and similarly prefixed directories keep their files")
  func unrelatedCopiesAreUntouched() throws {
    defer { cleanup() }
    let external = root.appending(path: "External/Inbox", directoryHint: .isDirectory)
      .appending(path: "note.html")
    let sibling = documents.appending(path: "InboxArchive", directoryHint: .isDirectory)
      .appending(path: "note.html")
    for url in [external, sibling] {
      try writeNote(at: url)

      OpenedFileSource.removeInboxCopy(at: url, documentsDirectory: documents)

      #expect(try Data(contentsOf: url) == original)
    }
  }

  @Test("Cleanup leaves Inbox directories and their contents alone")
  func directoriesAreUntouched() throws {
    defer { cleanup() }
    let directory = inbox.appending(path: "Nested", directoryHint: .isDirectory)
    let note = directory.appending(path: "note.html")
    try writeNote(at: note)

    OpenedFileSource.removeInboxCopy(at: directory, documentsDirectory: documents)

    #expect(try Data(contentsOf: note) == original)
  }

  #if !os(Windows)
  @Test("Cleanup cannot remove a file reached through a link outside the Inbox")
  func linksOutsideInboxAreUntouched() throws {
    defer { cleanup() }
    let external = root.appending(path: "External", directoryHint: .isDirectory)
    let note = external.appending(path: "note.html")
    try writeNote(at: note)
    let fileManager = FileManager.default
    try fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)
    let fileLink = inbox.appending(path: "linked-note.html")
    let directoryLink = inbox.appending(path: "Linked", directoryHint: .isDirectory)
    try fileManager.createSymbolicLink(at: fileLink, withDestinationURL: note)
    try fileManager.createSymbolicLink(at: directoryLink, withDestinationURL: external)

    OpenedFileSource.removeInboxCopy(at: fileLink, documentsDirectory: documents)
    OpenedFileSource.removeInboxCopy(
      at: directoryLink.appending(path: "note.html"), documentsDirectory: documents)

    #expect(try Data(contentsOf: fileLink) == original)
    #expect(try Data(contentsOf: note) == original)
  }
  #endif

  private func writeNote(at url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try original.write(to: url)
  }

  private func cleanup() {
    try? FileManager.default.removeItem(at: root)
  }
}
