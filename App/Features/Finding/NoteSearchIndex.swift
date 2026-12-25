import Core
import CoreSpotlight
import Foundation
import Persistence
import UniformTypeIdentifiers
import os

/// Keeps the names of the notes in the system's search, so a note is found without opening
/// the app first. Names only, on this device only; a deleted note goes at once.
@MainActor
final class NoteSearchIndex {
  private let index: any SearchIndex
  /// What the system has; nil when that is not known (at launch, after an error).
  private var stored: [UUID: String]?
  private var wanted: [UUID: String] = [:]
  private var work: Task<Void, Never>?

  init(index: any SearchIndex) {
    self.index = index
  }

  /// All notes there are now.
  func update(_ notes: [NoteSummary]) {
    wanted = Dictionary(notes.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
    guard work == nil, wanted != stored else { return }
    work = Task { await store() }
  }

  /// Until the last change is stored (tests).
  func finish() async { await work?.value }

  /// One change after another. Notes that change meanwhile are stored in the next round.
  private func store() async {
    defer { work = nil }
    while stored != wanted {
      let target = wanted
      do {
        if let stored {
          try await index.remove(stored.keys.filter { target[$0] == nil })
          try await index.add(target.filter { stored[$0.key] != $0.value })
        } else {
          // A note deleted just before the app ended may still be there.
          try await index.removeAll()
          try await index.add(target)
        }
        stored = target
      } catch {
        // The next change or launch starts over.
        Logger.app.error("Search index: \(error.logCode, privacy: .public)")
        stored = nil
        return
      }
    }
  }
}

/// The part of the system's search the notes need; tests use their own.
protocol SearchIndex: Sendable {
  func add(_ titles: [UUID: String]) async throws
  func remove(_ ids: [UUID]) async throws
  func removeAll() async throws
}

struct SystemSearchIndex: SearchIndex {
  /// Readable only while the device is unlocked, like the notes' own files.
  private var index: CSSearchableIndex {
    CSSearchableIndex(name: "notes", protectionClass: .complete)
  }

  func add(_ titles: [UUID: String]) async throws {
    guard CSSearchableIndex.isIndexingAvailable(), !titles.isEmpty else { return }
    let items = titles.map { id, title in
      let attributes = CSSearchableItemAttributeSet(contentType: .html)
      attributes.title = title
      let item = CSSearchableItem(
        uniqueIdentifier: id.uuidString, domainIdentifier: nil, attributeSet: attributes)
      // Otherwise it is gone after a month.
      item.expirationDate = .distantFuture
      return item
    }
    try await index.indexSearchableItems(items)
  }

  func remove(_ ids: [UUID]) async throws {
    guard CSSearchableIndex.isIndexingAvailable(), !ids.isEmpty else { return }
    try await index.deleteSearchableItems(withIdentifiers: ids.map(\.uuidString))
  }

  func removeAll() async throws {
    guard CSSearchableIndex.isIndexingAvailable() else { return }
    try await index.deleteAllSearchableItems()
  }

  /// The note of a tapped search result.
  static func noteID(in activity: NSUserActivity) -> UUID? {
    let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
    return identifier.flatMap { UUID(uuidString: $0) }
  }
}
