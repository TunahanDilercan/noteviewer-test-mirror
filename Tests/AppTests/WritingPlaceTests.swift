import Core
import Foundation
import PDFKit
import Persistence
import ReaderKit
import SwiftUI
import Testing
import UIKit

@testable import HTMLAIViewer

/// docs/20 K3 with the real page and the real writing view: Write opens where the student
/// was reading, Page returns to the page they wrote on.
@MainActor
@Suite("Write where you read")
struct WritingPlaceTests {
  private static let sectionCount = 60
  /// Sections of different length, with a table and a list, so pages do not simply share
  /// the note out evenly.
  private static let longNote: String = {
    let sections = (1...sectionCount).map { index in
      let text = String(
        repeating: "Water moves between the sea, the air and the land. ", count: 3 + index % 7)
      let extra =
        index.isMultiple(of: 5)
        ? "<table>" + String(repeating: "<tr><td>Rain</td><td>Snow</td></tr>", count: 8)
          + "</table>"
        : index.isMultiple(of: 3) ? "<ul><li>Sun</li><li>Sea</li><li>Cloud</li></ul>" : ""
      return "<h2>Part \(index).</h2><p>\(text)</p>\(extra)"
    }
    return "<!DOCTYPE html><html><head><title>Long</title></head><body>" + sections.joined()
      + "</body></html>"
  }()

  /// The first heading below the top of the screen, as "Part 12."
  private static let headingOnScreen = """
    [...document.querySelectorAll('h2')]
      .find(h => h.getBoundingClientRect().top >= 0)?.textContent ?? ''
    """

  private func openNote() async throws -> HostedReader {
    let reader = try await HostedReader(html: Self.longNote)
    let deadline = Date.now.addingTimeInterval(60)
    while !reader.events.contains(.loaded) || place(in: reader) == nil, Date.now < deadline {
      try await Task.sleep(for: .milliseconds(100))
    }
    try #require(place(in: reader) != nil, "the page has a layout")
    return reader
  }

  private func place(in reader: HostedReader) -> ReadingPlace? {
    reader.controller.place(atOffset: reader.controller.scrollOffset)
  }

  @Test("The heading being read is on the page that opens, or at most one page away")
  func headingIsOnThePageThatOpens() async throws {
    let reader = try await openNote()
    defer { reader.close() }
    let pdf = try #require(await reader.controller.pagedPDF())
    let document = try #require(PDFDocument(data: pdf))
    try #require(document.pageCount > 5)

    var distances: [Int] = []
    for step in 0..<10 {
      let target = try #require(ReadingPlace(page: step, pageCount: 10))
      try #require(reader.controller.scroll(to: target) == .reached)
      try await Task.sleep(for: .milliseconds(300))
      let heading = try #require(try await reader.webView?.answer(to: Self.headingOnScreen))
      let page = try #require(
        (0..<document.pageCount).first {
          document.page(at: $0)?.string?.contains(heading) == true
        }, "\(heading) is in the PDF")
      let reading = try #require(place(in: reader))
      var places = WritingPlaces()
      let opened = places.open(
        reading: reading, lastWrittenPage: nil, pageCount: document.pageCount)
      distances.append(page - opened)
    }
    // The screen shows the page that opens and the top of the next one.
    #expect(distances.allSatisfy { abs($0) <= 1 }, "\(distances) of \(document.pageCount) pages")
    #expect(
      distances.filter { (0...1).contains($0) }.count >= 8,
      "\(distances) of \(document.pageCount) pages")
  }

  @Test("Page stays where it was, unless the student went to another page to write")
  func goingBackAndForth() async throws {
    let reader = try await openNote()
    defer { reader.close() }
    let session = try await inkSession(for: reader)
    let pageCount = try #require(session.workingCopy?.pageCount)
    let keeper = WritingPlaceKeeper()
    let ink = InkController()
    let half = try #require(ReadingPlace(page: 1, pageCount: 2))
    try #require(reader.controller.scroll(to: half) == .reached)
    let offset = reader.controller.scrollOffset

    // A look at the writing view and back: the page has not moved.
    keeper.open(ink, session: session, reading: place(in: reader))
    #expect(ink.openingPage == half.page(of: pageCount))
    var writing = try await HostedInk(session: session, ink: ink)
    #expect(ink.shownPages?.visible.contains(half.page(of: pageCount)) == true)
    #expect(!keeper.close(ink, reader: reader.controller, reading: place(in: reader)))
    writing.close()
    #expect(reader.controller.scrollOffset == offset)

    // On to the first page: the live page goes there too, and Write opens it again.
    keeper.open(ink, session: session, reading: place(in: reader))
    writing = try await HostedInk(session: session, ink: ink)
    ink.show(page: 0)
    try await Task.sleep(for: .milliseconds(300))
    #expect(keeper.close(ink, reader: reader.controller, reading: place(in: reader)))
    let shown = ink.shownPages?.current
    writing.close()
    #expect(place(in: reader)?.page(of: pageCount) == shown)
    keeper.open(ink, session: session, reading: place(in: reader))
    #expect(ink.openingPage == shown)
  }

  @Test("Left the writing before the page had loaded: the page follows once it has")
  func pageFollowsAfterLoading() async throws {
    let reader = try await openNote()
    defer { reader.close() }
    let session = try await inkSession(for: reader)
    let pageCount = try #require(session.workingCopy?.pageCount)
    let keeper = WritingPlaceKeeper()
    let ink = InkController()
    keeper.open(ink, session: session, reading: nil)
    let writing = try await HostedInk(session: session, ink: ink)
    ink.show(page: pageCount / 2)
    try await Task.sleep(for: .milliseconds(300))
    #expect(!keeper.close(ink, reader: reader.controller, reading: nil))
    #expect(keeper.isWaitingForPage)
    let shown = try #require(ink.shownPages?.current)
    writing.close()

    #expect(keeper.pageIsReady(reader.controller, reading: place(in: reader)) == .reached)
    #expect(!keeper.isWaitingForPage)
    #expect(place(in: reader)?.page(of: pageCount) == shown)
  }

  @Test("A place that waited for the page gives way to a newer one, or is given up")
  func waitingPlaceIsNotAppliedLater() async throws {
    let reader = try await openNote()
    defer { reader.close() }
    let session = try await inkSession(for: reader)
    let pageCount = try #require(session.workingCopy?.pageCount)
    let keeper = WritingPlaceKeeper()
    let ink = InkController()
    func leave(from page: Int, reading: ReadingPlace?) async throws -> (moved: Bool, page: Int?) {
      keeper.open(ink, session: session, reading: reading)
      let writing = try await HostedInk(session: session, ink: ink)
      defer { writing.close() }
      ink.show(page: page)
      try await Task.sleep(for: .milliseconds(300))
      let shown = ink.shownPages?.current
      return (keeper.close(ink, reader: reader.controller, reading: reading), shown)
    }

    _ = try await leave(from: pageCount - 1, reading: nil)
    #expect(keeper.isWaitingForPage)
    let second = try await leave(from: 2, reading: place(in: reader))
    #expect(second.moved)
    #expect(!keeper.isWaitingForPage)
    #expect(keeper.pageIsReady(reader.controller, reading: place(in: reader)) == nil)
    #expect(place(in: reader)?.page(of: pageCount) == second.page)

    _ = try await leave(from: pageCount - 1, reading: nil)
    keeper.stopWaiting()
    #expect(keeper.pageIsReady(reader.controller, reading: place(in: reader)) == nil)
    #expect(place(in: reader)?.page(of: pageCount) == second.page)
  }

  @Test("Write chosen while the note is still loading waits for it; a failed page does not")
  func writeWaitsForThePage() async throws {
    let reader = try await HostedReader(html: Self.longNote)
    defer { reader.close() }
    let note = NoteSummary(title: "Long", source: .paste, byteSize: 1)
    let session = AppDependencies.inMemory([note]).inkSession(for: note.id)
    await session.load()
    #expect(!(await session.prepareWorkingCopy(from: reader.controller, page: { .failed })))
    #expect(
      !(await session.prepareWorkingCopy(
        from: reader.controller, patience: .milliseconds(200), page: { .loading })))
    #expect(session.workingCopy == nil)

    let isReady = await session.prepareWorkingCopy(
      from: reader.controller, patience: .seconds(60),
      page: { reader.events.contains(.loaded) ? .loaded : .loading })
    #expect(isReady)
    #expect((session.workingCopy?.pageCount ?? 0) > 5)
  }

  private func inkSession(for reader: HostedReader) async throws -> InkSession {
    let pdf = try #require(await reader.controller.pagedPDF())
    let document = try #require(PDFDocument(data: pdf))
    let size = try #require(document.page(at: 0)).bounds(for: .mediaBox).size
    let note = NoteSummary(title: "Long", source: .paste, byteSize: 1)
    let session = AppDependencies.inMemory([note]).inkSession(for: note.id)
    await session.load()
    try await session.createWorkingCopy(
      document: pdf, pageCount: document.pageCount,
      pageSize: InkSize(width: size.width, height: size.height))
    return session
  }
}

/// The writing view in a window, over whatever else is on screen.
@MainActor
private final class HostedInk {
  private let window: UIWindow

  init(session: InkSession, ink: InkController) async throws {
    let scene = try #require(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let url = try #require(session.documentURL)
    window = UIWindow(windowScene: scene)
    window.rootViewController = UIHostingController(
      rootView: InkDocumentView(
        documentURL: url, session: session, controller: ink, allowsFingerDrawing: true,
        pageLabel: { "\($0)/\($1)" }, hint: { _ in "" }))
    window.makeKeyAndVisible()
    // PDFKit puts its pages on screen in its own time.
    let deadline = Date.now.addingTimeInterval(20)
    while ink.shownPages?.visible.isEmpty != false, Date.now < deadline {
      try await Task.sleep(for: .milliseconds(100))
    }
    try await Task.sleep(for: .milliseconds(300))
  }

  func close() {
    window.isHidden = true
    window.rootViewController = nil
  }
}
