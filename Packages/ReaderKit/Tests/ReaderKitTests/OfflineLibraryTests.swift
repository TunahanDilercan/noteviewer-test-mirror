import Foundation
import Testing

@testable import ReaderKit

/// The bundled KaTeX is in the package. That a formula is drawn with it is tested inside
/// the app (`FormulaNoteTests`): WebKit loads no page in a bare package test.
@MainActor
@Suite("Bundled KaTeX")
struct OfflineLibraryTests {
  @Test(
    "The files are in the package",
    arguments: [
      "katex/katex.min.js", "katex/katex.min.css", "katex/contrib/auto-render.min.js",
      "katex/contrib/mhchem.min.js", "katex/fonts/KaTeX_Main-Regular.woff2",
      "katex/fonts/KaTeX_Math-Italic.woff2", "katex/LICENSE",
    ])
  func fileIsBundled(name: String) throws {
    let url = try #require(NoteSchemeHandler.libraryURL(name))
    #expect(try !Data(contentsOf: url).isEmpty)
  }
}
