import UIKit

/// The contrast of one text as it is on screen, for an element that holds nothing else.
enum PixelContrast {
  /// Between the text's color and the worst place of the background around it (WCAG ratio).
  /// Nil when the picture cannot be read.
  static func lowest(in image: UIImage) -> Double? {
    guard let picture = image.cgImage, picture.width > 0, picture.height > 1 else { return nil }
    let width = picture.width
    let height = picture.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let isDrawn = bytes.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard isDrawn else { return nil }
    let light = (0..<width * height).map { pixel in
      luminance(bytes[pixel * 4], bytes[pixel * 4 + 1], bytes[pixel * 4 + 2])
    }
    // No letter reaches the first and the last row: they are background only.
    let background = light.prefix(width) + light.suffix(width)
    let usual = background.sorted()[background.count / 2]
    guard let text = light.max(by: { abs($0 - usual) < abs($1 - usual) }) else { return nil }
    return background.map { ratio($0, text) }.min()
  }

  private static func luminance(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Double {
    func linear(_ value: UInt8) -> Double {
      let part = Double(value) / 255
      return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }

  private static func ratio(_ first: Double, _ second: Double) -> Double {
    (max(first, second) + 0.05) / (min(first, second) + 0.05)
  }
}
