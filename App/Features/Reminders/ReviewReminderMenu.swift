import Core
import SwiftUI
import UIKit

/// Remind Me to Review › Tomorrow, In 3 Days, In a Week. With a reminder set, it says when
/// it comes and can be removed.
struct ReviewReminderMenu: View {
  let reminders: ReviewReminders
  let noteID: UUID
  let title: String
  /// Not set; the window says why.
  let onFailure: (ReviewReminders.Outcome) -> Void

  var body: some View {
    Menu {
      Section {
        ForEach(ReviewDelay.allCases, id: \.self) { delay in
          Button {
            set(delay)
          } label: {
            Text(delay.title)
          }
          .accessibilityIdentifier("reader.remind.\(delay.rawValue)")
        }
      } header: {
        if let date = reminders.nextDate(for: noteID) {
          Text(date, format: .dateTime.weekday().day().month().hour().minute())
        }
      }
      if reminders.nextDate(for: noteID) != nil {
        Button(role: .destructive) {
          reminders.remove(noteID: noteID)
        } label: {
          Label {
            Text(.Reader.reminderRemove)
          } icon: {
            Image(systemName: "bell.slash")
          }
        }
        .accessibilityIdentifier("reader.remind.remove")
      }
    } label: {
      Label {
        Text(.Reader.reminderMenu)
      } icon: {
        Image(systemName: reminders.nextDate(for: noteID) == nil ? "bell" : "bell.fill")
      }
    }
    .accessibilityIdentifier("reader.remind")
  }

  private func set(_ delay: ReviewDelay) {
    Task {
      let outcome = await reminders.remind(noteID: noteID, title: title, after: delay)
      guard outcome == .set else { return onFailure(outcome) }
      UINotificationFeedbackGenerator().notificationOccurred(.success)
      AccessibilityNotification.Announcement(String(localized: .Library.hasReminder)).post()
    }
  }
}

extension ReviewDelay {
  fileprivate var title: LocalizedStringResource {
    switch self {
    case .tomorrow: .Reader.reminderTomorrow
    case .threeDays: .Reader.reminderThreeDays
    case .week: .Reader.reminderWeek
    }
  }
}

extension View {
  /// Says why no reminder was set and leads to the setting that allows it.
  func reminderPermissionAlert(isPresented: Binding<Bool>) -> some View {
    modifier(ReminderPermissionAlert(isPresented: isPresented))
  }
}

private struct ReminderPermissionAlert: ViewModifier {
  @Environment(\.openURL) private var openURL
  @Binding var isPresented: Bool

  func body(content: Content) -> some View {
    content.alert(
      Text(.Reader.reminderDeniedTitle), isPresented: $isPresented
    ) {
      Button {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
      } label: {
        Text(.Reader.reminderOpenSettings)
      }
      Button(role: .cancel) {
      } label: {
        Text(.Reader.cancel)
      }
    } message: {
      Text(.Reader.reminderDeniedMessage)
    }
  }
}
