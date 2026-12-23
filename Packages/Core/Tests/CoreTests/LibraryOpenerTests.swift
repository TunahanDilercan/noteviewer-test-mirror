import Foundation
import Testing

@testable import Core

/// The persistent library fails to open (controlled), then opens on Try Again.
@MainActor
@Suite("LibraryOpener")
struct LibraryOpenerTests {
  final class Library {}
  struct StoreUnavailable: Error {}

  /// Fails the first `failures` attempts, then opens one library per success.
  @MainActor
  final class Store {
    var failures: Int
    var opened: [Library] = []
    /// When set, an attempt waits here until the test lets it continue.
    var gate: CheckedContinuation<Void, Never>?
    var holdsAttempts = false

    init(failures: Int) { self.failures = failures }

    func open() async throws -> Library {
      if holdsAttempts { await withCheckedContinuation { gate = $0 } }
      if failures > 0 {
        failures -= 1
        throw StoreUnavailable()
      }
      let library = Library()
      opened.append(library)
      return library
    }
  }

  private let file1 = URL(filePath: "/tmp/inbox/ders-1.html")
  private let file2 = URL(filePath: "/tmp/inbox/ders-2.html")
  private let broken = URL(filePath: "/tmp/inbox/photo.jpg")

  /// The library's side of a file import: answers per file, records every attempt and
  /// what was saved or shown as an error.
  @MainActor
  final class Importer {
    var answers: [URL: [OpenedFileOutcome]] = [:]
    var attempts: [URL] = []
    var saved: [URL] = []
    var shownErrors: [URL] = []
    /// Runs during the first attempt (a file arriving while another one is saved).
    var duringFirstAttempt: (() -> Void)?

    func importFile(_ url: URL) async -> OpenedFileOutcome {
      attempts.append(url)
      if attempts.count == 1 { duringFirstAttempt?() }
      await Task.yield()
      var queued = answers[url] ?? []
      let outcome = queued.isEmpty ? .saved : queued.removeFirst()
      answers[url] = queued
      switch outcome {
      case .saved: saved.append(url)
      case .rejected: shownErrors.append(url)
      case .retryLater: break
      }
      return outcome
    }
  }

  private func openLibrary() async -> LibraryOpener<Library> {
    let opener = LibraryOpener { Library() }
    await opener.tryOpening()
    return opener
  }

  @Test("A store that cannot open gives no library at all, and nothing to import into")
  func failureOpensNothing() async {
    let store = Store(failures: 2)
    let opener = LibraryOpener { try await store.open() }

    await opener.tryOpening()
    #expect(opener.library == nil)
    guard case .unavailable = opener.state else {
      Issue.record("expected unavailable")
      return
    }

    opener.receive(file: file1)
    let importer = Importer()
    await opener.importPendingFiles(using: importer.importFile)
    #expect(importer.attempts.isEmpty, "a file is never imported into no library")
    #expect(opener.pendingFiles == [file1], "it waits")

    await opener.tryOpening()
    #expect(opener.library == nil, "still failing: still nothing")
    #expect(store.opened.isEmpty)
    #expect(opener.attempts == 2)
  }

  @Test("Try Again opens the real library once; files opened meanwhile are saved once, in order")
  func tryAgainOpensAndHandsOverFilesOnce() async throws {
    let store = Store(failures: 1)
    let opener = LibraryOpener { try await store.open() }
    await opener.tryOpening()
    opener.receive(file: file1)
    opener.receive(file: file2)

    await opener.tryOpening()

    let library = try #require(opener.library)
    #expect(store.opened.count == 1 && store.opened[0] === library)
    let importer = Importer()
    await opener.importPendingFiles(using: importer.importFile)
    await opener.importPendingFiles(using: importer.importFile)
    #expect(importer.saved == [file1, file2], "in order")
    #expect(importer.attempts == [file1, file2], "each once")
    #expect(opener.pendingFiles.isEmpty)

    await opener.tryOpening()
    #expect(store.opened.count == 1, "an open library is never opened again")
    #expect(opener.library === library)
  }

  @Test("Try Again tapped while an attempt is running starts no second attempt")
  func doubleTapIsOneAttempt() async throws {
    let store = Store(failures: 0)
    store.holdsAttempts = true
    let opener = LibraryOpener { try await store.open() }

    let first = Task { await opener.tryOpening() }
    while store.gate == nil { await Task.yield() }
    await opener.tryOpening()  // second tap while the first attempt waits
    #expect(opener.attempts == 1)
    guard case .opening = opener.state else {
      Issue.record("expected opening")
      return
    }

    store.gate?.resume()
    await first.value
    #expect(store.opened.count == 1)
    #expect(opener.library != nil)
  }

  // MARK: - The queue of opened files

  @Test("First file waits, a second arrives, the first save fails once: both saved once, in order")
  func firstFailsOnceWhileSecondArrives() async {
    let opener = await openLibrary()
    let importer = Importer()
    importer.answers[file1] = [.retryLater]
    importer.duringFirstAttempt = { opener.receive(file: self.file2) }
    opener.receive(file: file1)

    await opener.importPendingFiles(using: importer.importFile)

    #expect(importer.attempts == [file1], "the pass stops at the waiting file")
    #expect(opener.pendingFiles == [file1, file2], "first still first; nothing dropped")
    #expect(importer.saved.isEmpty)

    await opener.importPendingFiles(using: importer.importFile)  // the retry

    #expect(importer.saved == [file1, file2])
    #expect(importer.attempts == [file1, file1, file2], "file 2 saved once, after file 1")
    #expect(opener.pendingFiles.isEmpty)
  }

  @Test("A file that can never be a note is shown and skipped; the next one is saved")
  func permanentErrorMovesOn() async {
    let opener = await openLibrary()
    let importer = Importer()
    importer.answers[broken] = [.rejected]
    opener.receive(file: broken)
    opener.receive(file: file1)

    await opener.importPendingFiles(using: importer.importFile)

    #expect(importer.shownErrors == [broken])
    #expect(importer.saved == [file1])
    #expect(opener.pendingFiles.isEmpty)
  }

  @Test("A second pass while one runs does nothing; files arriving join the running pass")
  func onePassAtATime() async {
    let opener = await openLibrary()
    let importer = Importer()
    opener.receive(file: file1)
    importer.duringFirstAttempt = {
      opener.receive(file: self.file2)
      Task { await opener.importPendingFiles(using: importer.importFile) }
    }

    await opener.importPendingFiles(using: importer.importFile)
    for _ in 0..<10 { await Task.yield() }

    #expect(importer.attempts == [file1, file2], "one pass, each file once")
    #expect(opener.pendingFiles.isEmpty)
  }
}
