import Core
import Foundation
import PencilKit
import os

/// UI tests only (`-UITestSeedRecoveredInk`): keeps a drawing of three strokes as a
/// recovered copy of page 1, the way a conflict leaves one, so "Recover Writing" can be
/// opened, restored and edited on a single simulator. Does nothing in normal use.
@MainActor
enum UITestInkSeed {
  private static var didSeed = false

  static func seedIfRequested(session: InkSession, directory: URL) async {
    if UITestSupport.writesByHand, session.drawing(page: 0) == nil, let copy = session.workingCopy {
      let drawing =
        UITestSupport.writesOnHeart
        ? UITestHandwriting.heart(pageWidth: copy.pageSize.width)
        : UITestHandwriting.drawing(
          pageWidth: copy.pageSize.width,
          isRightToLeft: Locale.current.language.characterDirection == .rightToLeft)
      session.update(page: 0, drawing: drawing.dataRepresentation(), from: UUID())
    }
    guard UITestSupport.seedsRecoveredInk, !didSeed, let copy = session.workingCopy else {
      return
    }
    didSeed = true
    let strokes = (0..<3).map { index in
      let y = CGFloat(140 + index * 40)
      let points = [CGPoint(x: 80, y: y), CGPoint(x: 280, y: y)].enumerated().map {
        offset, location in
        PKStrokePoint(
          location: location, timeOffset: Double(offset) * 0.1,
          size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0,
          altitude: .pi / 2)
      }
      return PKStroke(
        ink: PKInk(.pen, color: .black),
        path: PKStrokePath(controlPoints: points, creationDate: .now))
    }
    let drawing = PKDrawing(strokes: strokes).dataRepresentation()
    do {
      try await InkStore(directory: directory).keepRecovered(drawing, for: copy.pageID(0))
    } catch {
      Logger.app.error("UI test ink seed failed: \(String(describing: error), privacy: .public)")
    }
    await session.refreshRecoveredPages()
  }
}
