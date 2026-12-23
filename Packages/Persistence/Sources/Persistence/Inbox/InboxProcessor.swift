import Core
import Foundation

/// The outcome of one pass over the share-extension inbox.
public struct InboxResult: Sendable, Equatable {
  /// Notes created (or found again) from deliveries.
  public var imported: [NoteSummary] = []
  /// Deliveries the app can never import (not HTML, unreadable…); removed from the inbox.
  /// The app shows the first one to the user, since the extension already said "sent".
  public var rejected: [CoreError] = []
  /// Deliveries left in the inbox after a temporary failure (payload unreadable, storage);
  /// retried next time.
  public var retryLater = 0
  /// Deliveries kept because their `info.json` is missing or damaged.
  public var unreadable = 0
  /// The inbox folder exists but could not be listed; nothing was imported.
  public var inboxUnreadable = false

  /// Whether shared notes are waiting that the user should know about (Try Again).
  /// An inbox that does not exist yet and deliveries still being written are normal.
  public var hasWaitingDeliveries: Bool {
    retryLater > 0 || unreadable > 0 || inboxUnreadable
  }

  public init() {}
}

/// Imports ready deliveries from the App Group inbox (review finding 1):
/// success → remove; permanent content rejection → remove and report;
/// storage failure → keep for the next launch or activation.
public struct InboxProcessor: Sendable {
  /// Extensions killed mid-write leave `.partial` folders; older ones are removed.
  public static let stalePartialAge: TimeInterval = 60 * 60

  private let inbox: InboxService
  private let importer: ImportService

  public init(inbox: InboxService, importer: ImportService) {
    self.inbox = inbox
    self.importer = importer
  }

  public func process(fallbackEncodings: [String.Encoding]) async -> InboxResult {
    var result = InboxResult()
    try? inbox.removeStalePartials(olderThan: Self.stalePartialAge)
    let scan: InboxScan
    do {
      scan = try inbox.scan()
    } catch {
      result.inboxUnreadable = true
      return result
    }
    result.unreadable = scan.unreadable

    for delivery in scan.deliveries {
      guard let payload = try? delivery.payload() else {
        result.retryLater += 1
        continue
      }
      let content: ImportPayload =
        delivery.info.kind == .text
        ? .text(String(decoding: payload, as: UTF8.self))
        : .file(payload, filename: delivery.info.filename)
      let request = ImportRequest(
        payload: content, source: .shareExtension, deliveryID: delivery.id,
        fallbackEncodings: fallbackEncodings)
      do {
        result.imported.append(try await importer.importNote(request))
        try? inbox.remove(delivery.id)
      } catch {
        switch error {
        case .content(let reason):
          result.rejected.append(reason)
          try? inbox.remove(delivery.id)
        case .storage:
          result.retryLater += 1
        }
      }
    }
    return result
  }
}
