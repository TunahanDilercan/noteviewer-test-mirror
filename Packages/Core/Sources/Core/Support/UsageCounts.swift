import Foundation

/// How often things worked and did not, counted on the device (docs/27 §4). Nothing is ever
/// sent: a user can add the `report` to a feedback mail and reads all of it there.
///
/// Holds no title, content, address or time of day. Per note only its id and the day it was
/// added are kept, to count a note once; both go when the note is deleted (`forget`).
public struct UsageCounts: Codable, Equatable, Sendable {
  /// Where a note came from. One made with the app's own prompt is counted apart, or our
  /// own suggestions would look like notes people receive.
  public enum Origin: String, CaseIterable, Sendable {
    case received, pasted, ownPrompt, sample
  }

  /// What was counted. Raw values are stored and shown in the report: never rename one.
  enum Counter: String, CaseIterable {
    case addedReceived, addedPasted, addedOwnPrompt, addedSample
    case secondNoteInTwoWeeks, openedOnLaterDay, writtenOn
    case pdfMade, severalPDFsInOneVisit, proShown, proBought
    case failedEmpty, failedFragment, failedReact, failedMarkdown, failedPlainText
    case failedEncoding, failedTooLarge, failedStorage
  }

  private struct NoteDays: Codable, Equatable {
    var added: Date
    var openedLater = false
    var writtenOn = false
  }

  private var counts: [String: Int] = [:]
  /// Notes that asked for a library the app does not carry, by the library's name.
  private var missing: [String: Int] = [:]
  private var notes: [UUID: NoteDays] = [:]
  /// The day of the first note that is not the sample; nil again once the second came.
  private var firstNote: Date?
  private var hasSecondNote = false

  public init() {}

  // MARK: - Counting

  /// A note was added. The same note delivered again counts once.
  /// - Parameters:
  ///   - missing: libraries the note wants and the app does not carry.
  ///   - hasOtherOnlineContent: it also wants something we have no name for. Only that it
  ///     does, never the address.
  public mutating func added(
    _ note: UUID, from origin: Origin, missing: Set<KnownLibrary> = [],
    hasOtherOnlineContent: Bool = false, now: Date = .now, calendar: Calendar = .current
  ) {
    guard notes[note] == nil else { return }
    let day = calendar.startOfDay(for: now)
    notes[note] = NoteDays(added: day)
    count(Self.counter(for: origin))
    for library in missing { self.missing[library.rawValue, default: 0] += 1 }
    if hasOtherOnlineContent { self.missing["other", default: 0] += 1 }
    guard origin != .sample, !hasSecondNote else { return }
    guard let first = firstNote else {
      firstNote = day
      return
    }
    hasSecondNote = true
    firstNote = nil
    let days = calendar.dateComponents([.day], from: first, to: day).day ?? .max
    if (0...14).contains(days) { count(.secondNoteInTwoWeeks) }
  }

  /// A file or text did not become a note. Every attempt counts.
  public mutating func failed(_ reason: CoreError) {
    count(Self.counter(for: reason))
  }

  public mutating func failedToStore() { count(.failedStorage) }

  /// A note was opened. Coming back on a later day counts once per note.
  public mutating func opened(_ note: UUID, now: Date = .now, calendar: Calendar = .current) {
    guard let days = notes[note], !days.openedLater,
      calendar.startOfDay(for: now) > days.added
    else { return }
    notes[note]?.openedLater = true
    count(.openedOnLaterDay)
  }

  /// Someone wrote on a note: once per note.
  public mutating func wrote(on note: UUID) {
    guard let days = notes[note], !days.writtenOn else { return }
    notes[note]?.writtenOn = true
    count(.writtenOn)
  }

  /// A PDF was made.
  /// - Parameter before: how many were made since the app was opened, without this one.
  public mutating func madePDF(before: Int) {
    count(.pdfMade)
    if before == 1 { count(.severalPDFsInOneVisit) }
  }

  public mutating func showedPro() { count(.proShown) }
  public mutating func boughtPro() { count(.proBought) }

  /// The note was deleted: its id and day go, the sums stay.
  public mutating func forget(_ note: UUID) { notes[note] = nil }

  // MARK: - Report

  /// One line per count, only what happened, in a fixed order. Empty when nothing did.
  public var report: String {
    let known = Counter.allCases.compactMap { counter in
      counts[counter.rawValue].map { "\(counter.rawValue): \($0)" }
    }
    let libraries = missing.sorted { $0.key < $1.key }.map { "missing \($0.key): \($0.value)" }
    return (known + libraries).joined(separator: "\n")
  }

  // MARK: - Helpers

  private mutating func count(_ counter: Counter) {
    counts[counter.rawValue, default: 0] += 1
  }

  private static func counter(for origin: Origin) -> Counter {
    switch origin {
    case .received: .addedReceived
    case .pasted: .addedPasted
    case .ownPrompt: .addedOwnPrompt
    case .sample: .addedSample
    }
  }

  private static func counter(for reason: CoreError) -> Counter {
    switch reason {
    case .emptyInput: .failedEmpty
    case .undecodable: .failedEncoding
    case .tooLarge: .failedTooLarge
    case .notHTMLDocument(let kind):
      switch kind {
      case .htmlDocument, .htmlFragment: .failedFragment
      case .jsxSource: .failedReact
      case .markdown: .failedMarkdown
      case .plainText: .failedPlainText
      case .empty: .failedEmpty
      }
    }
  }
}
