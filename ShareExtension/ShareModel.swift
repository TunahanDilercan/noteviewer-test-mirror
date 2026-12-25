import Core
import Foundation
import Observation
import Persistence

/// State of one share session.
@Observable
@MainActor
final class ShareModel {
  enum State: Equatable {
    case saving
    /// Handed to the app; with several files, `except` says why one was left out.
    case saved(except: ShareIntakeError?)
    case failed(ShareIntakeError)
  }

  private(set) var state: State = .saving
  /// A note is being written for the app; closing now would cut that short.
  private(set) var isHandingOver = false
  private var isCancelled = false
  private var hasSent = false
  /// What is still to be saved; after a pass, what Try Again can still save.
  private var waiting: [SharedItem] = []
  private let inbox: InboxService?

  init(inbox: InboxService? = ShareIntake.appInbox) {
    self.inbox = inbox
  }

  func start(with items: [NSExtensionItem]) async {
    waiting = ShareIntake.items(in: items)
    await saveWaiting()
  }

  /// Try Again after a temporary failure. A second tap finds the first one saving.
  func retry() async {
    guard canRetry else { return }
    await saveWaiting()
  }

  /// The user closed the sheet: what is not written yet is not saved later.
  func cancel() { isCancelled = true }

  var isSaving: Bool { state == .saving }

  var canRetry: Bool { !isSaving && !waiting.isEmpty }

  /// One file at a time: an extension has little memory.
  private func saveWaiting() async {
    state = .saving
    var problems: [ShareIntakeError] = []
    var again: [SharedItem] = []
    for var item in waiting {
      do {
        let payload = try await read(&item)
        guard !isCancelled else { return }
        try await handOver(payload)
        hasSent = true
      } catch {
        problems.append(error)
        if error.isRetryable { again.append(item) }
      }
    }
    waiting = again
    // The button under the message must fit what the message says.
    let problem = problems.first(where: \.isRetryable) ?? problems.first
    state = hasSent ? .saved(except: problem) : .failed(problem ?? .nothingSupported)
  }

  private func read(_ item: inout SharedItem) async throws(ShareIntakeError) -> SharedPayload {
    if let payload = item.payload { return payload }
    let payload = try await ShareIntake.read(item)
    item.payload = payload
    return payload
  }

  private func handOver(_ payload: SharedPayload) async throws(ShareIntakeError) {
    isHandingOver = true
    defer { isHandingOver = false }
    try await ShareIntake.deliver(payload, to: inbox)
  }
}
