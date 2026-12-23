import PencilKit
import Testing
import UIKit

@testable import HTMLAIViewer

@MainActor
@Suite("Ink page overlay")
struct InkPageOverlayTests {
  private let page = CGSize(width: 600, height: 800)

  private func stroke(from start: CGPoint, to end: CGPoint) -> PKStroke {
    let points = [start, end].map {
      PKStrokePoint(
        location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1,
        azimuth: 0, altitude: .pi / 2)
    }
    return PKStroke(
      ink: PKInk(.pen, color: .black),
      path: PKStrokePath(controlPoints: points, creationDate: .now))
  }

  @Test("In Dark Mode ink keeps its color: the page is white paper")
  func inkIsShownAsOnWhitePaper() throws {
    let window = UIWindow(windowScene: try #require(UIWindowScene.connected))
    window.overrideUserInterfaceStyle = .dark
    let overlay = InkPageOverlay(pageIndex: 0, pageSize: page)
    window.addSubview(overlay)
    window.isHidden = false
    overlay.layoutIfNeeded()
    #expect(overlay.traitCollection.userInterfaceStyle == .dark)
    #expect(overlay.canvas.traitCollection.userInterfaceStyle == .light)
  }

  @Test("Stored ink that cannot be decoded is not written over")
  func unreadableInkIsNotWritable() {
    let overlay = InkPageOverlay(pageIndex: 0, pageSize: page)
    overlay.show(storedDrawing: Data("damaged".utf8))
    #expect(!overlay.canvas.isUserInteractionEnabled)
    #expect(!PKDrawing.isBlank(Data("damaged".utf8)), "still counts as writing")
    #expect(PKDrawing.isBlank(PKDrawing().dataRepresentation()))
  }

  @Test("Ink is stored in page points and shown scaled: content and ink move together")
  func inkFollowsThePageScale() throws {
    let overlay = InkPageOverlay(pageIndex: 0, pageSize: page)
    overlay.frame = CGRect(origin: .zero, size: CGSize(width: 300, height: 400))  // half size
    overlay.layoutIfNeeded()

    // The user circles something at (50…100, 50) on the half-size page.
    overlay.canvas.drawing = PKDrawing(strokes: [
      stroke(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 100, y: 50))
    ])
    let stored = try PKDrawing(data: try #require(overlay.storedDrawingIfUserChanged()))
    #expect(abs(stored.bounds.midX - 150) < 5, "stored at page point 150, not screen point 75")

    // Same page, now shown twice as wide (rotation, wider window, zoom).
    let wide = InkPageOverlay(pageIndex: 0, pageSize: page)
    wide.frame = CGRect(origin: .zero, size: page)
    wide.show(storedDrawing: stored.dataRepresentation())
    wide.layoutIfNeeded()
    #expect(abs(wide.canvas.drawing.bounds.midX - 150) < 5)
    #expect(wide.storedDrawingIfUserChanged() == nil, "showing stored ink is not a new stroke")
  }
}
