import Core
import Foundation
import Testing

@Suite("Usage counts")
struct UsageCountsTests {
  private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Istanbul") ?? .gmt
    return calendar
  }()
  private let start = Date(timeIntervalSince1970: 1_790_000_000)

  private func day(_ days: Int) -> Date { start.addingTimeInterval(Double(days) * 86_400) }

  private func lines(_ counts: UsageCounts) -> [String] {
    counts.report.split(separator: "\n").map(String.init)
  }

  @Test("Nothing happened, nothing to report")
  func empty() {
    #expect(UsageCounts().report.isEmpty)
  }

  @Test("Each origin has its own count", arguments: UsageCounts.Origin.allCases)
  func origins(origin: UsageCounts.Origin) {
    var counts = UsageCounts()
    counts.added(UUID(), from: origin, now: start, calendar: calendar)
    let name =
      switch origin {
      case .received: "addedReceived"
      case .pasted: "addedPasted"
      case .ownPrompt: "addedOwnPrompt"
      case .sample: "addedSample"
      }
    #expect(lines(counts) == ["\(name): 1"])
  }

  @Test("The same note delivered twice is one note, failed attempts all count")
  func repeats() {
    var counts = UsageCounts()
    let note = UUID()
    counts.added(note, from: .received, missing: [.mermaid], now: start, calendar: calendar)
    counts.added(note, from: .received, missing: [.mermaid], now: day(1), calendar: calendar)
    counts.failed(.emptyInput)
    counts.failed(.emptyInput)
    #expect(lines(counts) == ["addedReceived: 1", "failedEmpty: 2", "missing mermaid: 1"])
  }

  @Test("A second note counts up to two weeks after the first", arguments: [0, 14, 15, 40])
  func secondNote(days: Int) {
    var counts = UsageCounts()
    counts.added(UUID(), from: .received, now: start, calendar: calendar)
    counts.added(UUID(), from: .pasted, now: day(days), calendar: calendar)
    #expect(counts.report.contains("secondNoteInTwoWeeks: 1") == (days <= 14))
  }

  @Test("The sample is not a first or second note, and a third one changes nothing")
  func secondNoteIsReal() {
    var counts = UsageCounts()
    counts.added(UUID(), from: .sample, now: start, calendar: calendar)
    counts.added(UUID(), from: .received, now: start, calendar: calendar)
    #expect(!counts.report.contains("secondNoteInTwoWeeks"))
    counts.added(UUID(), from: .received, now: day(20), calendar: calendar)
    counts.added(UUID(), from: .received, now: day(21), calendar: calendar)
    #expect(!counts.report.contains("secondNoteInTwoWeeks"))
  }

  @Test("Coming back counts from the next day on, once per note")
  func openedLater() {
    var counts = UsageCounts()
    let note = UUID()
    counts.added(note, from: .received, now: start, calendar: calendar)
    counts.opened(note, now: start.addingTimeInterval(60), calendar: calendar)
    #expect(!counts.report.contains("openedOnLaterDay"))
    counts.opened(note, now: day(1), calendar: calendar)
    counts.opened(note, now: day(2), calendar: calendar)
    #expect(counts.report.contains("openedOnLaterDay: 1"))
  }

  @Test("A clock set back is not a later day and not a second note in two weeks")
  func clockSetBack() {
    var counts = UsageCounts()
    let note = UUID()
    counts.added(note, from: .received, now: start, calendar: calendar)
    counts.opened(note, now: day(-3), calendar: calendar)
    counts.added(UUID(), from: .received, now: day(-3), calendar: calendar)
    #expect(lines(counts) == ["addedReceived: 2"])
  }

  @Test("Writing counts once per note")
  func writing() {
    var counts = UsageCounts()
    let notes = [UUID(), UUID()]
    for note in notes { counts.added(note, from: .received, now: start, calendar: calendar) }
    for note in notes + notes { counts.wrote(on: note) }
    #expect(counts.report.contains("writtenOn: 2"))
  }

  @Test("Several PDFs in one visit are one such visit")
  func pdfs() {
    var counts = UsageCounts()
    for before in [0, 1, 2, 0, 0, 1] { counts.madePDF(before: before) }
    #expect(lines(counts) == ["pdfMade: 6", "severalPDFsInOneVisit: 2"])
  }

  @Test("Every reason a file is refused has a count")
  func reasons() {
    var counts = UsageCounts()
    let kinds: [ContentKind] = [.htmlFragment, .jsxSource, .markdown, .plainText, .empty]
    for kind in kinds { counts.failed(.notHTMLDocument(kind: kind)) }
    counts.failed(.undecodable)
    counts.failed(.tooLarge(byteCount: 9_999_999, limit: 8_388_608))
    counts.failedToStore()
    #expect(
      lines(counts) == [
        "failedEmpty: 1", "failedFragment: 1", "failedReact: 1", "failedMarkdown: 1",
        "failedPlainText: 1", "failedEncoding: 1", "failedTooLarge: 1", "failedStorage: 1",
      ])
  }

  @Test("Pro screen and purchase")
  func pro() {
    var counts = UsageCounts()
    counts.showedPro()
    counts.showedPro()
    counts.boughtPro()
    #expect(lines(counts) == ["proShown: 2", "proBought: 1"])
  }

  /// A report must be safe to send: known words and numbers, whatever the notes were.
  @Test("The report has only known words and numbers")
  func reportIsAnonymous() throws {
    var counts = UsageCounts()
    let note = UUID()
    counts.added(
      note, from: .received, missing: Set(KnownLibrary.allCases), hasOtherOnlineContent: true,
      now: start, calendar: calendar)
    counts.opened(note, now: day(1), calendar: calendar)
    counts.wrote(on: note)
    #expect(counts.report.contains("missing other: 1"))
    #expect(lines(counts).count == 3 + KnownLibrary.allCases.count + 1)
    for line in lines(counts) {
      #expect(line.wholeMatch(of: /(missing )?[A-Za-z0-9]+: [0-9]+/) != nil, "\(line)")
    }
  }

  @Test("A deleted note leaves its sums and no trace of itself")
  func forgets() throws {
    var counts = UsageCounts()
    let note = UUID()
    counts.added(note, from: .received, now: start, calendar: calendar)
    counts.wrote(on: note)
    let before = counts.report
    counts.forget(note)
    #expect(counts.report == before)
    let stored = String(decoding: try JSONEncoder().encode(counts), as: UTF8.self)
    #expect(!stored.localizedCaseInsensitiveContains(note.uuidString))
    counts.wrote(on: note)
    #expect(counts.report == before)
  }

  @Test("Counts survive being stored")
  func stored() throws {
    var counts = UsageCounts()
    let note = UUID()
    counts.added(note, from: .received, missing: [.react], now: start, calendar: calendar)
    var again = try JSONDecoder().decode(UsageCounts.self, from: JSONEncoder().encode(counts))
    #expect(again == counts)
    again.added(note, from: .received, now: day(1), calendar: calendar)
    #expect(again == counts)
    again.added(UUID(), from: .received, now: day(1), calendar: calendar)
    #expect(again.report.contains("secondNoteInTwoWeeks: 1"))
  }
}
