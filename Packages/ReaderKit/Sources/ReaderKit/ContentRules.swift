import Foundation
import WebKit

public enum ReaderError: Error, Sendable {
  /// The content blocker could not be compiled; the reader must not open without it.
  case rulesUnavailable
}

/// Second line of defense next to the CSP: a content blocker that refuses every load
/// except the app's own scheme and inline `data:`/`blob:`/`about:` (docs/13 §8).
@MainActor
public enum ContentRules {
  static let identifier = "note-offline-v1"
  static let json = """
    [
      {"trigger": {"url-filter": ".*"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "^note:"}, "action": {"type": "ignore-previous-rules"}},
      {"trigger": {"url-filter": "^data:"}, "action": {"type": "ignore-previous-rules"}},
      {"trigger": {"url-filter": "^blob:"}, "action": {"type": "ignore-previous-rules"}},
      {"trigger": {"url-filter": "^about:"}, "action": {"type": "ignore-previous-rules"}}
    ]
    """

  private static var cached: WKContentRuleList?

  /// The compiled offline rule list (compiled once, then cached by WebKit and in memory).
  public static func offline() async throws(ReaderError) -> WKContentRuleList {
    if let cached { return cached }
    let store: WKContentRuleListStore = WKContentRuleListStore.default()
    do {
      if let existing = try await store.contentRuleList(forIdentifier: identifier) {
        cached = existing
        return existing
      }
    } catch {
      // Not compiled yet: fall through and compile.
    }
    do {
      guard
        let compiled = try await store.compileContentRuleList(
          forIdentifier: identifier, encodedContentRuleList: json)
      else { throw ReaderError.rulesUnavailable }
      cached = compiled
      return compiled
    } catch {
      throw .rulesUnavailable
    }
  }
}

/// Per-note web data (localStorage, IndexedDB…), kept in a data store named by the note id.
@MainActor
public enum NoteWebData {
  public static func store(for noteID: UUID) -> WKWebsiteDataStore {
    let store = WKWebsiteDataStore(forIdentifier: noteID)
    NetworkBlock.apply(to: store)
    return store
  }

  /// The notes that have web data on this device, deleted ones included.
  public static func storedIDs() async -> [UUID] {
    startWebKit()
    return await WKWebsiteDataStore.allDataStoreIdentifiers
  }

  /// Erases a note's saved answers. WebKit refuses while a web view still uses them; the
  /// reader's own needs a moment to go away. Throws when they are still there after that,
  /// e.g. because the note is open in another window.
  public static func remove(for noteID: UUID) async throws {
    // A note that was never opened has none, and asking WebKit to remove nothing can still
    // take minutes on a busy device.
    guard await storedIDs().contains(noteID) else { return }
    for _ in 1..<removalAttempts {
      do {
        return try await WKWebsiteDataStore.remove(forIdentifier: noteID)
      } catch {
        try await Task.sleep(for: .milliseconds(300))
      }
    }
    try await WKWebsiteDataStore.remove(forIdentifier: noteID)
  }

  /// What the note's page saved, in WebKit's own format, for a backup.
  public static func answers(for noteID: UUID) async throws -> Data {
    startWebKit()
    return try await store(for: noteID).fetchData(of: [WKWebsiteDataTypeLocalStorage])
  }

  /// Puts them back, for a note no page has open.
  public static func restoreAnswers(_ data: Data, for noteID: UUID) async throws {
    startWebKit()
    try await store(for: noteID).restoreData(data)
  }

  private static let removalAttempts = 10

  /// Listing and removing stores do not start WebKit themselves and crash the app when no
  /// page was opened before them (at launch, or deleting a note that was never opened).
  /// Asking for the default store starts it; nothing is ever saved there.
  private static func startWebKit() {
    _ = WKWebsiteDataStore.default()
  }
}
