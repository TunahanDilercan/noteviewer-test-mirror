import CoreGraphics
import PDFKit
import Testing
import UIKit

/// A page of a PDF drawn at 1 px per point, to ask where a colour is.
struct PagePixels {
  typealias Colour = @Sendable (_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Bool

  static let red: Colour = { $0 > 200 && $1 < 80 && $2 < 80 }
  static let blue: Colour = { $0 < 80 && $1 < 80 && $2 > 200 }
  static let green: Colour = { $0 < 80 && $1 > 170 && $2 < 130 }
  static let dark: Colour = { $0 < 80 && $1 < 80 && $2 < 80 }

  let width: Int
  let height: Int
  private var bytes: [UInt8]

  init(_ page: PDFPage) throws {
    let size = page.bounds(for: .mediaBox).size
    let width = Int(size.width)
    let height = Int(size.height)
    self.width = width
    self.height = height
    bytes = [UInt8](repeating: 0, count: width * height * 4)
    let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.setFillColor(UIColor.white.cgColor)
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      page.draw(with: .mediaBox, to: context)
      return true
    }
    try #require(drawn, "bitmap context")
  }

  func rows(with colour: Colour) -> Int {
    (0..<height).count { row in (0..<width).contains { matches(colour, row: row, column: $0) } }
  }

  func columns(with colour: Colour) -> Int {
    (0..<width).count { column in
      (0..<height).contains { matches(colour, row: $0, column: column) }
    }
  }

  private func matches(_ colour: Colour, row: Int, column: Int) -> Bool {
    let start = (row * width + column) * 4
    return colour(bytes[start], bytes[start + 1], bytes[start + 2])
  }
}
