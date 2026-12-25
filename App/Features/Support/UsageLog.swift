import Core
import Foundation
import Persistence

/// Keeps the app's `UsageCounts` on this device, shared by every window. Nothing is sent
/// from here: `SupportScreen` shows the report and the user decides.
@MainActor
final class UsageLog {
  private static let key = "usageCounts"

  private(set) var counts: UsageCounts
  /// Nil for throwaway libraries (previews, tests): nothing outlives them.
  private let defaults: UserDefaults?
  private var pdfsThisVisit = 0

  init(defaults: UserDefaults? = nil) {
    self.defaults = defaults
    counts =
      defaults?.data(forKey: Self.key)
      .flatMap { try? JSONDecoder().decode(UsageCounts.self, from: $0) } ?? UsageCounts()
  }

  func count(_ change: (inout UsageCounts) -> Void) {
    let before = counts
    change(&counts)
    guard counts != before else { return }
    defaults?.set(try? JSONEncoder().encode(counts), forKey: Self.key)
  }

  /// Which libraries a note misses is read from its render copy, apart from the import, so
  /// opening the note does not wait for it.
  @discardableResult
  func added(
    _ note: NoteSummary, from origin: UsageCounts.Origin, files: NoteFileStore
  ) -> Task<Void, Never>? {
    guard note.requiresNetwork else {
      count { $0.added(note.id, from: origin) }
      return nil
    }
    let render = files.renderURL(for: note.id)
    return Task {
      // Gone already: the note was deleted meanwhile, and nothing about it is kept.
      guard let missing = await Self.missingContent(in: render) else { return }
      count {
        $0.added(
          note.id, from: origin, missing: missing.libraries,
          hasOtherOnlineContent: missing.hasOther)
      }
    }
  }

  func madePDF() {
    count { $0.madePDF(before: pdfsThisVisit) }
    pdfsThisVisit += 1
  }

  @concurrent
  private nonisolated static func missingContent(in render: URL) async -> MissingContent? {
    guard let html = try? String(contentsOf: render, encoding: .utf8) else { return nil }
    return DependencyScanner.missingContent(in: html)
  }
}

extension UsageCounts.Origin {
  /// Where a note came from; pasted ones say themselves whether our own prompt made them.
  init(_ source: SourceKind) {
    switch source {
    case .openIn, .filePicker, .shareExtension: self = .received
    case .paste: self = .pasted
    case .sample: self = .sample
    }
  }
}
