import Foundation
import SwiftData

/// SwiftData-backed repository. All model access stays inside this actor; callers only
/// see `NoteSummary` values.
@ModelActor
public actor SwiftDataNoteRepository: NoteRepository {
  /// Tests only: how many upcoming saves fail as if the store rejected them.
  private var simulatedSaveFailures = 0

  public func allNotes() throws -> [NoteSummary] {
    try modelContext.fetch(FetchDescriptor<NoteRecord>())
      .map(\.summary)
      .sorted(by: NoteOrdering.libraryOrder)
  }

  public func note(id: UUID) throws -> NoteSummary? {
    try record(id: id)?.summary
  }

  /// Public factory; the `@ModelActor` initializer is not guaranteed to be public.
  public static func make(container: ModelContainer) -> SwiftDataNoteRepository {
    SwiftDataNoteRepository(modelContainer: container)
  }

  public func note(deliveryID: UUID) throws -> NoteSummary? {
    let target: UUID? = deliveryID
    let match = #Predicate<NoteRecord> { $0.deliveryID == target }
    var descriptor = FetchDescriptor(predicate: match)
    descriptor.fetchLimit = 1
    return try modelContext.fetch(descriptor).first?.summary
  }

  public func allIDs() throws -> Set<UUID> {
    var descriptor = FetchDescriptor<NoteRecord>()
    descriptor.propertiesToFetch = [\.id]
    return Set(try modelContext.fetch(descriptor).map(\.id))
  }

  /// Idempotent: inserting an id that already exists keeps the stored note (a retried
  /// delivery, or a record restored by reconciliation, must not become a duplicate).
  public func insert(_ note: NoteSummary, deliveryID: UUID?) throws {
    guard try record(id: note.id) == nil else { return }
    modelContext.insert(NoteRecord(note, deliveryID: deliveryID))
    // A failed save must not leave the insert pending: a later fetch would see it, the
    // idempotency check would skip the retry, and the note would never be saved.
    try saveOrRollBack()
  }

  public func update(id: UUID, _ change: NoteChange) throws {
    guard let record = try record(id: id) else { return }
    try change.validateFolderLimit(moving: id, notes: allNotes)
    record.apply(change)
    try saveOrRollBack()
  }

  public func delete(id: UUID) throws {
    guard let record = try record(id: id) else { return }
    modelContext.delete(record)
    try saveOrRollBack()
  }

  /// Makes the next `count` saves fail (tests of the rollback path).
  func simulateSaveFailures(_ count: Int) {
    simulatedSaveFailures = count
  }

  private func saveOrRollBack() throws {
    do {
      if simulatedSaveFailures > 0 {
        simulatedSaveFailures -= 1
        throw SimulatedSaveFailure()
      }
      try modelContext.save()
    } catch {
      modelContext.rollback()
      throw error
    }
  }

  private func record(id: UUID) throws -> NoteRecord? {
    let match = #Predicate<NoteRecord> { $0.id == id }
    var descriptor = FetchDescriptor(predicate: match)
    descriptor.fetchLimit = 1
    return try modelContext.fetch(descriptor).first
  }
}

struct SimulatedSaveFailure: Error {}
