import Core
import Foundation
import PencilKit
import UIKit

/// UI tests only (`-UITestHandwriting`): what a student might write on the sample note, so
/// pictures of the app show handwriting instead of the straight line a test can draw. Only
/// shapes and a formula, the same in every language.
@MainActor
enum UITestHandwriting {
  private static let red = UIColor(red: 0.85, green: 0.16, blue: 0.2, alpha: 1)
  private static let blue = UIColor(red: 0.12, green: 0.31, blue: 0.85, alpha: 1)
  private static let orange = UIColor(red: 0.95, green: 0.5, blue: 0, alpha: 1)

  /// - Parameter width: the page's width. The places were measured on an A4 page, 595 wide.
  static func drawing(pageWidth width: CGFloat, isRightToLeft: Bool) -> PKDrawing {
    var strokes = [highlight(isRightToLeft: isRightToLeft), cloudRing]
    strokes += formula + arrows
    strokes.append(star(at: CGPoint(x: isRightToLeft ? 84 : 511, y: 526)))
    let scale = width / 595
    return PKDrawing(strokes: strokes)
      .transformed(using: CGAffineTransform(scaleX: scale, y: scale))
  }

  /// A place in the sample's diagram (360 x 200) as a place on the page.
  private static func inDiagram(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: 50 + 1.378 * x, y: 120.5 + 1.378 * y)
  }

  /// Around the clouds, a little open and not quite round, as drawn in one go.
  private static var cloudRing: PKStroke {
    let points = stride(from: -2.5, through: 4.2, by: 0.12).map { (angle: CGFloat) -> CGPoint in
      let drift: CGFloat = 1 + 0.012 * angle
      let x: CGFloat = 73 * drift * cos(angle)
      let y: CGFloat = 32 * drift * sin(angle)
      return inDiagram(230 + x, 44 + y)
    }
    return stroke(points, color: red, width: 3.4)
  }

  /// H₂O, left of the rising vapour.
  private static var formula: [PKStroke] {
    let two: [(CGFloat, CGFloat)] = [
      (37, 130), (39, 126), (43, 125), (46, 128), (44, 133), (40, 138), (36, 143), (41, 142),
      (47, 143),
    ]
    let ring = stride(from: -1.8, through: 4.8, by: 0.2).map { (angle: CGFloat) -> CGPoint in
      let x: CGFloat = 8.5 * cos(angle)
      let y: CGFloat = 12 * sin(angle)
      return inDiagram(60 + x, 124 + y)
    }
    return [
      stroke(line((14, 112), (13, 137), bend: 1), color: blue, width: 3),
      stroke(line((29, 111), (28, 137), bend: -1), color: blue, width: 3),
      stroke(line((13, 125), (29, 123), bend: 1), color: blue, width: 3),
      stroke(filled(two.map { inDiagram($0.0, $0.1) }, step: 0.34), color: blue, width: 2.4),
      stroke(ring, color: blue, width: 3),
    ]
  }

  /// Up beside the formula, down beside the rain.
  private static var arrows: [PKStroke] {
    [
      stroke(line((78, 140), (80, 108), bend: 2), color: blue, width: 3),
      stroke(line((73, 116), (80, 107), bend: 0), color: blue, width: 3),
      stroke(line((87, 115), (80, 107), bend: 0), color: blue, width: 3),
      stroke(line((349, 100), (347, 146), bend: -3), color: blue, width: 3),
      stroke(line((340, 137), (347, 147), bend: 0), color: blue, width: 3),
      stroke(line((355, 136), (347, 147), bend: 0), color: blue, width: 3),
    ]
  }

  private static func star(at center: CGPoint) -> PKStroke {
    let corners = (0...5).map { (index: Int) -> CGPoint in
      let turn: CGFloat = 4 * .pi / 5
      let angle: CGFloat = CGFloat(index) * turn - .pi / 2
      let x: CGFloat = 15 * cos(angle)
      let y: CGFloat = 14 * sin(angle)
      return CGPoint(x: center.x + x, y: center.y + y)
    }
    return stroke(filled(corners, step: 0.1), color: orange, width: 2.8)
  }

  /// Over the first words of the first paragraph.
  private static func highlight(isRightToLeft: Bool) -> PKStroke {
    let start: CGFloat = isRightToLeft ? 545 : 50
    let direction: CGFloat = isRightToLeft ? -1 : 1
    let points = stride(from: 0, through: 190, by: 10).map { (distance: CGFloat) -> CGPoint in
      let wave: CGFloat = sin(distance / 45)
      return CGPoint(x: start + direction * distance, y: 469 + wave)
    }
    return stroke(
      points, ink: PKInk(.marker, color: .systemYellow.withAlphaComponent(0.45)), width: 15)
  }

  /// A line in the diagram, bent sideways in the middle.
  private static func line(
    _ from: (CGFloat, CGFloat), _ to: (CGFloat, CGFloat), bend: CGFloat
  ) -> [CGPoint] {
    stride(from: 0, through: 1, by: 0.1).map { (step: CGFloat) -> CGPoint in
      let side: CGFloat = bend * sin(step * .pi)
      let x: CGFloat = from.0 + (to.0 - from.0) * step
      let y: CGFloat = from.1 + (to.1 - from.1) * step
      return inDiagram(x + side, y)
    }
  }

  /// More points between the given ones; PencilKit rounds the corners.
  static func filled(_ points: [CGPoint], step: CGFloat) -> [CGPoint] {
    var result: [CGPoint] = []
    for (from, to) in zip(points, points.dropFirst()) {
      for part in stride(from: 0, to: 1, by: step) {
        let x: CGFloat = from.x + (to.x - from.x) * part
        let y: CGFloat = from.y + (to.y - from.y) * part
        result.append(CGPoint(x: x, y: y))
      }
    }
    return result + points.suffix(1)
  }

  static func stroke(_ points: [CGPoint], color: UIColor, width: CGFloat) -> PKStroke {
    stroke(points, ink: PKInk(.pen, color: color), width: width)
  }

  static func stroke(_ points: [CGPoint], ink: PKInk, width: CGFloat) -> PKStroke {
    let path = points.enumerated().map { index, location in
      // A hand presses a little more and less along the way.
      let pressure: CGFloat = 1 + 0.12 * sin(CGFloat(index) * 0.7)
      return PKStrokePoint(
        location: location, timeOffset: Double(index) * 0.01,
        size: CGSize(width: width * pressure, height: width * pressure), opacity: 1, force: 1,
        azimuth: 0, altitude: .pi / 2)
    }
    return PKStroke(ink: ink, path: PKStrokePath(controlPoints: path, creationDate: .now))
  }
}
