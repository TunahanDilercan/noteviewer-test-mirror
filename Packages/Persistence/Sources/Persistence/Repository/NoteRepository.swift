import Foundation

/// Metadata storage for notes. The app talks to this protocol only; SwiftData stays an
/// implementation detail (docs/13 §2).
public protocol NoteRepository: Sendable {
  /// All notes, most recent first.
  func allNotes() async throws -> [NoteSummary]
  func note(id: UUID) async throws -> NoteSummary?
  func note(deliveryID: UUID) async throws -> NoteSummary?
  func allIDs() async throws -> Set<UUID>
  func insert(_ note: NoteSummary, deliveryID: UUID?) async throws
  func update(id: UUID, _ change: NoteChange) async throws
  func delete(id: UUID) async throws
}

public enum FolderLimitError: Error, Equatable {
  case reached
}

extension NoteChange {
  /// Run inside the repository actor so two windows cannot claim the same slot.
  func validateFolderLimit(moving id: UUID, notes: () throws -> [NoteSummary]) throws {
    guard case .folder(let target?, let limit?) = self else { return }
    let current = try notes()
    guard !current.contains(where: { $0.folder == target }) else { return }
    let remaining = Set(current.lazy.filter { $0.id != id }.compactMap(\.folder))
    guard remaining.count < limit else { throw FolderLimitError.reached }
  }
}

/// Repository for previews and tests. Same ordering rules as the SwiftData one.
public actor InMemoryNoteRepository: NoteRepository {
  private var notes: [UUID: NoteSummary] = [:]
  private var deliveries: [UUID: UUID] = [:]

  public init(_ notes: [NoteSummary] = []) {
    for note in notes { self.notes[note.id] = note }
  }

  public func allNotes() -> [NoteSummary] {
    notes.values.sorted(by: NoteOrdering.libraryOrder)
  }

  public func note(id: UUID) -> NoteSummary? { notes[id] }

  public func note(deliveryID: UUID) -> NoteSummary? {
    deliveries[deliveryID].flatMap { notes[$0] }
  }

  public func allIDs() -> Set<UUID> { Set(notes.keys) }

  /// Idempotent: inserting an id that already exists keeps the stored note.
  public func insert(_ note: NoteSummary, deliveryID: UUID?) {
    guard notes[note.id] == nil else { return }
    notes[note.id] = note
    if let deliveryID { deliveries[deliveryID] = note.id }
  }

  public func update(id: UUID, _ change: NoteChange) throws {
    guard let note = notes[id] else { return }
    try change.validateFolderLimit(moving: id) { Array(notes.values) }
    notes[id] = note.applying(change)
  }

  public func delete(id: UUID) {
    notes[id] = nil
    deliveries = deliveries.filter { $0.value != id }
  }
}

enum NoteOrdering {
  /// Most recent first; ties broken by id so the order is stable.
  static func libraryOrder(_ lhs: NoteSummary, _ rhs: NoteSummary) -> Bool {
    if lhs.recency != rhs.recency { return lhs.recency > rhs.recency }
    return lhs.id.uuidString < rhs.id.uuidString
  }
}
