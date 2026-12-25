import Core
import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

/// Reminders with a stand-in for the notification system; the real one is checked on a
/// device.
@MainActor
@Suite("Review reminders")
struct ReviewRemindersTests {
  private final class FakeCenter: ReminderCenter {
    var allows = true
    var asked = 0
    var pending: [String: Date] = [:]
    var titles: [String: String] = [:]

    func requestPermission() async -> Bool {
      asked += 1
      return allows
    }
    func add(identifier: String, title: String, body: String, date: Date) async throws {
      pending[identifier] = date
      titles[identifier] = title
    }
    func remove(identifier: String) { pending[identifier] = nil }
    func pendingDates() async -> [String: Date] { pending }
  }

  @Test("One reminder per note; a new one replaces it, removing takes it away")
  func onePerNote() async {
    let center = FakeCenter()
    let reminders = ReviewReminders(center: center)
    let id = UUID()
    #expect(center.asked == 0, "permission is not asked before it is needed")

    #expect(await reminders.remind(noteID: id, title: "Mitosis", after: .week) == .set)
    #expect(await reminders.remind(noteID: id, title: "Mitosis", after: .tomorrow) == .set)
    #expect(center.pending.count == 1)
    #expect(reminders.dates[id] == center.pending.values.first)

    reminders.remove(noteID: id)
    #expect(center.pending.isEmpty)
    #expect(reminders.dates[id] == nil)
  }

  @Test("A renamed note's reminder keeps its time; a note without one gets none")
  func renamed() async {
    let center = FakeCenter()
    let reminders = ReviewReminders(center: center)
    let id = UUID()
    #expect(await reminders.remind(noteID: id, title: "Document", after: .week) == .set)
    let date = reminders.dates[id]

    await reminders.rename(noteID: id, title: "Mitosis")
    #expect(Array(center.titles.values) == ["Mitosis"])
    #expect(reminders.dates[id] == date)
    #expect(center.pending.values.first == date)
    #expect(center.asked == 1, "renaming asks for nothing")

    await reminders.rename(noteID: UUID(), title: "Meiosis")
    #expect(center.pending.count == 1)
  }

  @Test("Without permission nothing looks set")
  func denied() async {
    let center = FakeCenter()
    center.allows = false
    let reminders = ReviewReminders(center: center)
    let id = UUID()
    #expect(await reminders.remind(noteID: id, title: "Mitosis", after: .week) == .notAllowed)
    #expect(reminders.dates.isEmpty)
  }

  @Test("After a launch the pending reminders are known; other notifications are ignored")
  func refresh() async {
    let center = FakeCenter()
    let id = UUID()
    center.pending = [ReminderIdentifier.make(id): .now, "something.else": .now, "review.x": .now]
    let reminders = ReviewReminders(center: center)
    await reminders.refresh()
    #expect(Array(reminders.dates.keys) == [id])
    #expect(reminders.nextDate(for: id, now: .distantPast) != nil)
    #expect(reminders.nextDate(for: id, now: .distantFuture) == nil, "it came already")
  }

  @Test("Deleting a note takes its reminder with it")
  func deletedNote() async throws {
    let center = FakeCenter()
    let reminders = ReviewReminders(center: center)
    let dependencies = AppDependencies.inMemory(reminders: reminders)
    let note = try await dependencies.importer.importNote(
      ImportRequest(payload: .text("<html><body><p>Hi</p></body></html>"), source: .paste))
    #expect(await reminders.remind(noteID: note.id, title: "Hi", after: .week) == .set)
    try await dependencies.delete(note.id)
    #expect(center.pending.isEmpty)
  }
}
