import Foundation

/// UI tests only: `-UITestRemindersOff` stands for a user who said no to notifications. A
/// simulator asks once and keeps the answer, so the real refusal cannot be repeated there.
@MainActor
enum UITestReminders {
  static func make() -> ReviewReminders? {
    guard UITestSupport.hasRemindersOff else { return nil }
    return ReviewReminders(center: RefusingCenter())
  }

  private struct RefusingCenter: ReminderCenter {
    func requestPermission() async -> Bool { false }
    func add(identifier: String, title: String, body: String, date: Date) async throws {}
    func remove(identifier: String) {}
    func pendingDates() async -> [String: Date] { [:] }
  }
}
