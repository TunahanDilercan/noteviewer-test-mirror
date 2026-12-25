import UIKit
import WebKit

/// Poster-size notes: laid out for one fixed width far beyond any screen.
///
/// WebKit shows such a page at full size with no way to zoom out, and printing cuts off
/// what does not fit after shrinking it to half (run 51842809953: the last corner of a
/// 3000 x 4000 poster was on no sheet). So the reader shows it whole first, and paper
/// becomes one page of the poster's own size.
extension WKWebView {
  /// The page's size when it is a poster, in CSS pixels.
  func posterSize(within limit: Duration = .seconds(1)) async -> CGSize? {
    guard bounds.width > 0 else { return nil }
    return await withCheckedContinuation { continuation in
      let reply = Reply<CGSize?>(continuation)
      callAsyncJavaScript(
        PosterPage.measure, arguments: ["view": Double(bounds.width)], in: nil, in: .defaultClient
      ) { result in
        let sides = (try? result.get()) as? [Double]
        reply.send(sides.flatMap(PosterPage.size))
      }
      Task {
        try? await Task.sleep(for: limit)
        reply.send(nil)
      }
    }
  }

  /// Lays a poster out at its own width, which lets the user see all of it and zoom in.
  /// - Returns: whether the page is a poster.
  func showsWholePoster() async -> Bool {
    guard let size = await posterSize() else { return false }
    return await finishes(PosterPage.widen(to: size.width), within: .seconds(1))
  }

  /// The poster as a PDF with one page of its own size. Its words stay text.
  func posterPDF(_ size: CGSize) async -> Data? {
    let style = overrideUserInterfaceStyle
    if traitCollection.userInterfaceStyle == .dark {
      // Ink is written on light paper; a poster that is always dark stays as designed.
      overrideUserInterfaceStyle = .light
      _ = await finishes(PosterPage.untilLight, within: .seconds(1))
    }
    defer { overrideUserInterfaceStyle = style }
    guard let data = try? await pdf(configuration: WKPDFConfiguration()), !data.isEmpty
    else { return nil }
    return PosterPage.trimmed(data, to: size)
  }
}

enum PosterPage {
  /// Printing shrinks a page to half its size at most: about 1046 pixels fit on A4.
  static let narrowest = 1000.0
  /// A PDF page can be 14,400 points long.
  static let longest = 14_000.0

  /// Checked here too: the numbers come from the page.
  static func size(_ sides: [Double]) -> CGSize? {
    guard sides.count == 2, sides.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= longest }),
      sides[0] >= narrowest
    else { return nil }
    return CGSize(width: sides[0], height: sides[1])
  }

  /// The PDF without the empty space below the poster, drawn again as text and lines.
  static func trimmed(_ data: Data, to size: CGSize) -> Data? {
    guard let document = CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init),
      document.numberOfPages == 1, let page = document.page(at: 1)
    else { return nil }
    let drawn = page.getBoxRect(.mediaBox)
    guard drawn.height > size.height + 1 else { return data }
    let bounds = CGRect(x: 0, y: 0, width: drawn.width, height: size.height)
    return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
      context.beginPage()
      // PDF pages count from the bottom, the renderer from the top.
      context.cgContext.translateBy(x: 0, y: drawn.height)
      context.cgContext.scaleBy(x: 1, y: -1)
      context.cgContext.drawPDFPage(page)
    }
  }

  /// A wide table in an ordinary note is no poster: something has to fill most of the page
  /// at that width.
  static let measure = """
    const page = document.scrollingElement ?? document.documentElement;
    const width = page.scrollWidth;
    if (width < \(Int(narrowest)) || width < view + 40 || !document.body) return null;
    const boxes = [document.body, ...Array.from(document.body.querySelectorAll('*')).slice(0, 600)]
      .map(element => element.getBoundingClientRect());
    // A page is never shorter than its window. Zoomed out on a phone, that window is far
    // longer than the poster.
    const end = Math.ceil(Math.max(...boxes.map(box => box.bottom)) + window.scrollY);
    const height = page.scrollHeight > page.clientHeight + 1
      ? page.scrollHeight : Math.min(page.scrollHeight, end);
    const fills = box => box.width >= width * 0.9 && box.height >= height * 0.6;
    return boxes.some(fills) ? [width, height] : null;
    """

  /// The smallest zoom WebKit allows without being asked is 0.25, too much for a phone.
  static func widen(to width: Double) -> String {
    """
    let meta = document.querySelector('meta[name="viewport" i]');
    if (!meta) {
      meta = document.createElement('meta');
      meta.name = 'viewport';
      document.head.append(meta);
    }
    const content = 'width=\(Int(width.rounded(.up))), minimum-scale=0.05';
    if (meta.content !== content) meta.content = content;
    return true;
    """
  }

  static let untilLight = """
    const dark = matchMedia('(prefers-color-scheme: dark)');
    while (dark.matches) await new Promise(resolve => setTimeout(resolve, 20));
    await new Promise(resolve => setTimeout(resolve, 50));
    return true;
    """
}
