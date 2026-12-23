import Core
import Foundation
import Observation
import UserNotifications
import os

/// "Remind me to review this note": one local notification per note, set only by the user.
/// The system keeps the reminders, so there is nothing else to store or to get out of
/// step. Permission is asked when the first reminder is set, never before.
@Observable
@MainActor
final class ReviewReminders {
  /// Notes with a reminder that has not come yet.
  private(set) var dates: [UUID: Date] = [:]
  /// The user wanted a reminder but notifications are off for the app.
  var isPermissionMissing = false

  private let center: any ReminderCenter

  init(center: any ReminderCenter) {
    self.center = center
  }

  /// Reads what is still pending; reminders that came are gone from the list.
  func refresh() async {
    var found: [UUID: Date] = [:]
    for (identifier, date) in await center.pendingDates() {
      if let id = ReminderIdentifier.noteID(in: identifier) { found[id] = date }
    }
    dates = found
  }

  /// Returns whether the reminder is set. A note has one reminder: a new one replaces it.
  @discardableResult
  func remind(noteID: UUID, title: String, after delay: ReviewDelay) async -> Bool {
    guard await center.requestPermission() else {
      isPermissionMissing = true
      return false
    }
    let date = delay.date()
    do {
      try await center.add(
        identifier: ReminderIdentifier.make(noteID), title: title,
        body: String(localized: .Reader.reminderBody), date: date)
    } catch {
      Logger.app.error("Reminder failed: \(error.logCode, privacy: .public)")
      return false
    }
    dates[noteID] = date
    return true
  }

  func remove(noteID: UUID) {
    center.remove(identifier: ReminderIdentifier.make(noteID))
    dates[noteID] = nil
  }
}

/// Names a note's notification, and finds the note again when it is tapped.
enum ReminderIdentifier {
  private static let prefix = "review."

  static func make(_ noteID: UUID) -> String { prefix + noteID.uuidString }

  static func noteID(in identifier: String) -> UUID? {
    guard identifier.hasPrefix(prefix) else { return nil }
    return UUID(uuidString: String(identifier.dropFirst(prefix.count)))
  }
}

/// The part of the notification system reminders need; tests use their own.
@MainActor
protocol ReminderCenter {
  func requestPermission() async -> Bool
  func add(identifier: String, title: String, body: String, date: Date) async throws
  func remove(identifier: String)
  func pendingDates() async -> [String: Date]
}

struct SystemReminderCenter: ReminderCenter {
  func requestPermission() async -> Bool {
    let center = UNUserNotificationCenter.current()
    return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
  }

  func add(identifier: String, title: String, body: String, date: Date) async throws {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    let parts = Calendar.current.dateComponents(
      [.year, .month, .day, .hour, .minute], from: date)
    let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
    try await UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
  }

  func remove(identifier: String) {
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [identifier])
    center.removeDeliveredNotifications(withIdentifiers: [identifier])
  }

  func pendingDates() async -> [String: Date] {
    let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
    var dates: [String: Date] = [:]
    for request in requests {
      let trigger = request.trigger as? UNCalendarNotificationTrigger
      if let date = trigger?.nextTriggerDate() { dates[request.identifier] = date }
    }
    return dates
  }
}

/// The note of a tapped reminder, until a library opens it. Listens from the very start of
/// the app: the tap that launched it is delivered before the library is open.
@Observable
@MainActor
final class ReminderTaps {
  static let shared = ReminderTaps()
  var openedNote: UUID?
  @ObservationIgnored private var handler: ReminderTapHandler?

  func listen() {
    let handler = ReminderTapHandler { [weak self] id in self?.openedNote = id }
    self.handler = handler
    UNUserNotificationCenter.current().delegate = handler
  }
}

/// The system calls this outside the main actor, so only the note's id crosses over.
private final class ReminderTapHandler: NSObject, UNUserNotificationCenterDelegate {
  private let open: @MainActor @Sendable (UUID) -> Void

  init(open: @escaping @MainActor @Sendable (UUID) -> Void) {
    self.open = open
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if let id = ReminderIdentifier.noteID(in: response.notification.request.identifier) {
      let open = self.open
      Task { @MainActor in open(id) }
    }
    completionHandler()
  }

  /// The app is open: still shown, the user asked for it.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound])
  }
}
