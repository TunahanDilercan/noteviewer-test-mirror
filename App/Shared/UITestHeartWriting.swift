import PencilKit
import UIKit

/// UI tests only (`-UITestHandwriting -UITestHeart`): what a student might write on the cut
/// heart. Shapes and a formula only, the same in every language.
extension UITestHandwriting {
  static func heart(pageWidth width: CGFloat) -> PKDrawing {
    let yellow = UIColor(red: 1, green: 0.84, blue: 0.2, alpha: 1)
    let white = UIColor.white
    // Around the left ventricle, which the question on the page asks for, a little open.
    let ring = stride(from: -2.2, through: 4.4, by: 0.14).map { (angle: CGFloat) -> CGPoint in
      let drift: CGFloat = 1 + 0.014 * angle
      return onHeart(0.645 + 0.082 * drift * cos(angle), 0.578 + 0.112 * drift * sin(angle))
    }
    var strokes = [stroke(ring, color: yellow, width: 3.6)]
    // An arrow to it from the free space on the right.
    let shaft = stride(from: 0, through: 1, by: 0.08).map { (step: CGFloat) -> CGPoint in
      onHeart(0.885 - 0.14 * step, 0.8 - 0.16 * step - 0.03 * sin(step * .pi))
    }
    strokes.append(stroke(shaft, color: yellow, width: 3.6))
    let barbs: [(CGFloat, CGFloat)] = [(0.79, 0.638), (0.763, 0.695)]
    for end in barbs {
      let head = filled([onHeart(end.0, end.1), onHeart(0.742, 0.636)], step: 0.2)
      strokes.append(stroke(head, color: yellow, width: 3.6))
    }
    strokes += oxygen(color: white)
    let scale = width / 595
    return PKDrawing(strokes: strokes)
      .transformed(using: CGAffineTransform(scaleX: scale, y: scale))
  }

  /// O₂ at the tail of the arrow: the blood in this half is rich in oxygen.
  private static func oxygen(color: UIColor) -> [PKStroke] {
    let ring = stride(from: -1.8, through: 4.8, by: 0.2).map { (angle: CGFloat) -> CGPoint in
      onHeart(0.885 + 0.026 * cos(angle), 0.855 + 0.038 * sin(angle))
    }
    let two: [(CGFloat, CGFloat)] = [
      (0.925, 0.873), (0.932, 0.862), (0.945, 0.863), (0.949, 0.874), (0.94, 0.888),
      (0.924, 0.905), (0.94, 0.903), (0.953, 0.905),
    ]
    let digit = filled(two.map { onHeart($0.0, $0.1) }, step: 0.34)
    return [
      stroke(ring, color: color, width: 3.2), stroke(digit, color: color, width: 2.6),
    ]
  }

  /// A place in the picture of the heart (0...1) as a place on an A4 page, 595 wide. The
  /// page is laid out as the screen was, so the two devices differ.
  private static func onHeart(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    let isPad = UIDevice.current.userInterfaceIdiom == .pad
    let frame =
      isPad
      ? CGRect(x: 62, y: 68, width: 471, height: 427)
      : CGRect(x: 70, y: 140, width: 484, height: 439)
    return CGPoint(x: frame.minX + x * frame.width, y: frame.minY + y * frame.height)
  }
}
