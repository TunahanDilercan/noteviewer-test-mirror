import Foundation
import Testing

@testable import ReaderKit

/// The bundled libraries are in the package. That notes work with them is tested inside the
/// app (`FormulaNoteTests`, `CarriedLibraryTests`): WebKit loads no page in a bare package
/// test.
@MainActor
@Suite("Bundled libraries")
struct OfflineLibraryTests {
  @Test(
    "The files are in the package",
    arguments: [
      "katex/katex.min.js", "katex/katex.min.css", "katex/contrib/auto-render.min.js",
      "katex/contrib/mhchem.min.js", "katex/fonts/KaTeX_Main-Regular.woff2",
      "katex/fonts/KaTeX_Math-Italic.woff2", "katex/LICENSE",
      "chartjs/chart.umd.min.js", "chartjs/LICENSE", "tailwindcss/play-3.js",
      "tailwindcss/play-3-plugins.js", "tailwindcss/browser-4.js", "tailwindcss/LICENSE",
    ])
  func fileIsBundled(name: String) throws {
    let url = try #require(NoteSchemeHandler.libraryURL(name))
    #expect(try !Data(contentsOf: url).isEmpty)
  }
}
