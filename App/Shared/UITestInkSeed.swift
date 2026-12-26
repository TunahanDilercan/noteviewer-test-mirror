import Core
import Foundation
import PencilKit
import os

/// UI tests only: what goes wrong with handwriting, made to happen on a single simulator.
/// `-UITestSeedRecoveredInk` keeps a drawing of three strokes as a recovered copy of page 1,
/// the way a conflict leaves one; `-UITestOtherWindow` saves it as another window would;
/// `-UITestFullDisk` refuses to save drawings for a while. Does nothing in normal use.
@MainActor
enum UITestInkSeed {
  private static var didSeed = false

  /// Where drawings are saved: the real disk, or one that is full for a few seconds.
  static func disk() -> InkFileSystem {
    guard UITestSupport.fillsDisk else { return .live }
    let live = InkFileSystem.live
    let hasRoomFrom = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
    var disk = live
    disk.write = { data, url in
      let now = ContinuousClock.now
      let hasRoom = hasRoomFrom.withLock { start in
        if start == nil, url.pathExtension == "drawing" { start = now + .seconds(8) }
        return start.map { now >= $0 } ?? true
      }
      guard hasRoom else { throw CocoaError(.fileWriteOutOfSpace) }
      try live.write(data, url)
    }
    return disk
  }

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
    guard UITestSupport.seedsRecoveredInk || UITestSupport.hasOtherWindow, !didSeed,
      let copy = session.workingCopy
    else { return }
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
      let store = InkStore(directory: directory)
      if UITestSupport.hasOtherWindow {
        _ = try await store.save(drawing, for: copy.pageID(0), baseRevision: 0)
        return
      }
      _ = try await store.keepRecovered(drawing, for: copy.pageID(0))
    } catch {
      Logger.app.error("UI test ink seed failed: \(String(describing: error), privacy: .public)")
    }
    await session.refreshRecoveredPages()
  }
}
