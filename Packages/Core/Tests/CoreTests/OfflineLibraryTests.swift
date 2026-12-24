import Foundation
import Testing

@testable import Core

/// Notes that load KaTeX, Chart.js or Tailwind from a CDN get the bundled copy in their
/// render copy.
@Suite("Offline libraries")
struct OfflineLibraryTests {
  @Test(
    "CDN addresses of KaTeX files map to the bundled file",
    arguments: [
      ("https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js", "katex.min.js"),
      ("https://cdn.jsdelivr.net/npm/katex/dist/katex.min.css", "katex.min.css"),
      ("//unpkg.com/katex@0.16/dist/katex.css?v=2", "katex.min.css"),
      ("https://cdnjs.cloudflare.com/ajax/libs/KaTeX/0.16.9/katex.min.js", "katex.min.js"),
      (
        "https://cdnjs.cloudflare.com/ajax/libs/KaTeX/0.16.9/contrib/auto-render.min.js",
        "contrib/auto-render.min.js"
      ),
      (
        "https://cdn.jsdelivr.net/npm/katex@latest/dist/contrib/mhchem.min.js",
        "contrib/mhchem.min.js"
      ),
      (
        "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/fonts/KaTeX_Main-Regular.woff2",
        "fonts/KaTeX_Main-Regular.woff2"
      ),
    ])
  func mapsAddresses(address: String, file: String) throws {
    let path = try #require(OfflineLibrary.localPath(for: address))
    #expect(path == "/_lib/katex/" + file)
    #expect(OfflineLibrary.file(atPath: path)?.name == "katex/" + file, "and it is served")
  }

  @Test(
    "Chart.js 3, 4 and addresses without a version map to the bundled file",
    arguments: [
      "https://cdn.jsdelivr.net/npm/chart.js",
      "https://cdn.jsdelivr.net/npm/chart.js/",
      "https://cdn.jsdelivr.net/npm/chart.js@4",
      "https://cdn.jsdelivr.net/npm/chart.js@^4.4.0",
      "https://cdn.jsdelivr.net/npm/chart.js@latest/dist/chart.umd.min.js",
      "https://cdn.jsdelivr.net/npm/chart.js@4.4.0/dist/chart.umd.js",
      "https://cdn.jsdelivr.net/npm/chart.js@3.9.1/dist/chart.min.js",
      "https://cdn.jsdelivr.net/npm/chart.js@3.9.1/dist/chart.js",
      "https://cdn.jsdelivr.net/gh/chartjs/Chart.js@4.4.0/dist/chart.umd.js",
      "https://unpkg.com/chart.js",
      "//unpkg.com/chart.js@4.4.0/dist/chart.umd.js?module=0#x",
      "https://cdnjs.cloudflare.com/ajax/libs/Chart.js/4.4.1/chart.umd.min.js",
      "https://cdnjs.cloudflare.com/ajax/libs/Chart.js/3.9.1/chart.min.js",
      "HTTPS://CDNJS.CLOUDFLARE.COM/ajax/libs/Chart.js/3.9.1/Chart.min.js",
    ])
  func mapsChartJS(address: String) {
    #expect(OfflineLibrary.localPath(for: address) == "/_lib/chartjs/chart.umd.min.js")
  }

  @Test(
    "Every Tailwind address gets the version it asks for",
    arguments: [
      ("https://cdn.tailwindcss.com", "play-3.js"),
      ("https://cdn.tailwindcss.com/", "play-3.js"),
      ("//cdn.tailwindcss.com/3.4.17", "play-3.js"),
      ("https://cdn.tailwindcss.com/3.3.0?plugins=", "play-3.js"),
      ("https://cdn.tailwindcss.com?plugins=typography", "play-3-plugins.js"),
      ("https://cdn.tailwindcss.com/?plugins=forms,container-queries", "play-3-plugins.js"),
      ("https://cdn.tailwindcss.com/3.4.1?x=1&plugins=forms@0.5.7", "play-3-plugins.js"),
      ("https://cdn.jsdelivr.net/npm/@tailwindcss/browser@4", "browser-4.js"),
      ("https://unpkg.com/@tailwindcss/browser@4.1.11", "browser-4.js"),
      ("https://cdn.jsdelivr.net/npm/@tailwindcss/browser", "browser-4.js"),
      (
        "https://cdn.jsdelivr.net/npm/@tailwindcss/browser@4.1/dist/index.global.min.js",
        "browser-4.js"
      ),
    ])
  func mapsTailwind(address: String, file: String) {
    #expect(OfflineLibrary.localPath(for: address) == "/_lib/tailwindcss/" + file)
  }

  /// A wrong version draws a wrong chart or look; the note then says what is missing.
  @Test(
    "Versions and builds the app does not carry are left alone",
    arguments: [
      "https://cdn.jsdelivr.net/npm/chart.js@2.9.4/dist/Chart.min.js",
      "https://cdn.jsdelivr.net/npm/chart.js@2",
      "https://cdnjs.cloudflare.com/ajax/libs/Chart.js/2.9.4/Chart.bundle.min.js",
      "https://cdn.jsdelivr.net/npm/chart.js@5",
      "https://cdn.jsdelivr.net/npm/chart.js@40.1",
      "https://cdn.jsdelivr.net/npm/chart.js@next",
      "https://cdn.jsdelivr.net/npm/chart.js/+esm",
      "https://cdn.jsdelivr.net/npm/chart.js@4.4.0/auto/+esm",
      "https://cdn.jsdelivr.net/npm/chart.js@3.9.1/dist/chart.esm.min.js",
      "https://cdn.jsdelivr.net/npm/chart.js@4.4.0/dist/helpers.js",
      "https://cdn.jsdelivr.net/npm/chartjs-plugin-datalabels@2",
      "https://esm.sh/chart.js",
      "https://example.com/js/chart.js",
      "https://cdn.tailwindcss.com/2.2.19",
      "https://cdn.tailwindcss.com/30",
      "https://cdn.tailwindcss.com/3.4.17/other.js",
      "https://cdn.tailwindcss.com.example.com",
      "https://cdn.jsdelivr.net/npm/tailwindcss@2.2.19/dist/tailwind.min.css",
      "https://cdnjs.cloudflare.com/ajax/libs/tailwindcss/2.2.19/tailwind.min.css",
      "https://cdn.jsdelivr.net/npm/@tailwindcss/browser@5",
      "https://cdn.jsdelivr.net/npm/@other/browser@4",
      "https://cdn.jsdelivr.net/npm/browser@4",
    ])
  func leavesOtherVersions(address: String) {
    #expect(OfflineLibrary.localPath(for: address) == nil)
  }

  @Test(
    "Other addresses are left alone",
    arguments: [
      "https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js",
      "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.mjs",
      "https://cdn.jsdelivr.net/npm/react-katex@3/dist/katex.min.js",
      "https://example.com/katex.min.js",
      "https://katex/dist", "https://", "https:///npm/chart.js", "//", "chart.js",
      "katex/katex.min.js",
      "",
    ])
  func leavesOthers(address: String) {
    #expect(OfflineLibrary.localPath(for: address) == nil)
  }

  @Test(
    "Only bundled files are served",
    arguments: [
      "/", "/index.html", "/_lib/", "/_lib/katex/", "/_lib/katex/katex.js",
      "/_lib/katex/LICENSE", "/_lib/katex/../../Info.plist",
      "/_lib/katex/fonts/../katex.min.js", "/_lib/katex/fonts/KaTeX_Main-Regular.ttf",
      "/_lib/katex/fonts/KaTeX_Missing-Regular.woff2",
      "/_lib/chartjs/README.md", "/_lib/tailwindcss/LICENSE", "/_lib/tailwindcss/browser-3.js",
    ])
  func servesNothingElse(path: String) {
    #expect(OfflineLibrary.file(atPath: path) == nil)
  }

  @Test("Tags are pointed at the bundled files; checksums go, the rest stays")
  func rewritesTags() {
    let base = "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist"
    let html = """
      <!DOCTYPE html><html><head>
      <LINK rel="stylesheet" href='\(base)/katex.min.css' integrity="sha384-a" crossorigin="anonymous">
      <script defer src=\(base)/katex.min.js crossorigin integrity='sha384-b'></script>
      <script defer src="\(base)/contrib/auto-render.min.js"
        onload="[1].map(x => renderMathInElement(document.body))"></script>
      <script src="https://unpkg.com/mermaid@11" integrity="sha384-c"></script>
      </head><body><p>Formül \\( a > b \\) – 光</p></body></html>
      """
    let expected = """
      <!DOCTYPE html><html><head>
      <LINK rel="stylesheet" href="/_lib/katex/katex.min.css"  >
      <script defer src="/_lib/katex/katex.min.js"  ></script>
      <script defer src="/_lib/katex/contrib/auto-render.min.js"
        onload="[1].map(x => renderMathInElement(document.body))"></script>
      <script src="https://unpkg.com/mermaid@11" integrity="sha384-c"></script>
      </head><body><p>Formül \\( a > b \\) – 光</p></body></html>
      """
    #expect(OfflineLibrary.localize(html) == expected)
  }

  @Test("Charts and styles are pointed at the bundled files, the note's own setup stays")
  func rewritesChartAndTailwindTags() {
    let html = """
      <link rel="preconnect" href="https://cdn.tailwindcss.com">
      <link rel="stylesheet" href="https://cdn.tailwindcss.com">
      <link rel="preload" as="script" href="https://cdn.jsdelivr.net/npm/chart.js">
      <script src="https://cdn.tailwindcss.com?plugins=forms,typography"></script>
      <script>tailwind.config = { theme: {} }; const s = "https://cdn.tailwindcss.com";</script>
      <script type="text/javascript" SRC='https://cdn.jsdelivr.net/npm/chart.js' async></script>
      """
    let expected = """
      <link rel="preconnect" href="https://cdn.tailwindcss.com">
      <link rel="stylesheet" href="https://cdn.tailwindcss.com">
      <link rel="preload" as="script" href="/_lib/chartjs/chart.umd.min.js">
      <script src="/_lib/tailwindcss/play-3-plugins.js"></script>
      <script>tailwind.config = { theme: {} }; const s = "https://cdn.tailwindcss.com";</script>
      <script type="text/javascript" src="/_lib/chartjs/chart.umd.min.js" async></script>
      """
    #expect(OfflineLibrary.localize(html) == expected)
    #expect(OfflineLibrary.localize(expected) == expected, "a second pass changes nothing")
  }

  @Test(
    "Text that only shows such a tag, and unfinished markup, stay as they are",
    arguments: [
      "<!-- <script src=\"https://unpkg.com/katex/dist/katex.min.js\"></script> -->",
      "<script>let s = '<script src=\"https://unpkg.com/katex/dist/katex.min.js\">'</script>",
      "<p>&lt;script src=\"https://unpkg.com/katex/dist/katex.min.js\"&gt;</p>",
      "<a href=\"https://unpkg.com/katex/dist/katex.min.js\">katex</a>",
      "<p>katex < 3 <script src=\"https://unpkg.com/katex/dist/katex.min.js",
      "<textarea><script src=\"https://unpkg.com/katex/dist/katex.min.js\"></script></textarea>",
      "<title><script src=\"https://unpkg.com/katex/dist/katex.min.js\"></script></title>",
      "<script>a='</scripture>';b='<script src=\"https://unpkg.com/katex/dist/katex.js\">'</script>",
      "katex <", "katex <!--", "katex <script", "katex <script>",
    ])
  func leavesText(html: String) {
    #expect(OfflineLibrary.localize(html) == html)
  }

  @Test(
    "A note that loads a carried library needs no network; its original stays as it was",
    arguments: [
      "https://cdn.jsdelivr.net/npm/chart.js", "https://cdn.tailwindcss.com",
      "https://cdn.jsdelivr.net/npm/@tailwindcss/browser@4",
    ])
  func carriedLibraryWorksOffline(address: String) throws {
    let page =
      "<!DOCTYPE html><html><head><title>Not</title><script src=\"\(address)\"></script></head></html>"
    let note = try DocumentPreparer.prepare(.file(Data(page.utf8), filename: nil))
    #expect(!note.requiresNetwork)
    #expect(!note.render.contains(address))
    #expect(note.original == Data(page.utf8))
  }

  @Test("A KaTeX note needs no network any more; its original keeps the CDN address")
  func noteWorksOffline() throws {
    let page = """
      <!DOCTYPE html><html><head><meta charset="utf-8"><title>Türev</title>
      <script defer src="https://unpkg.com/katex@0.16.11/dist/katex.min.js"></script>
      </head><body>x</body></html>
      """
    let katex = try DocumentPreparer.prepare(.file(Data(page.utf8), filename: nil))
    #expect(!katex.requiresNetwork)
    #expect(katex.render.contains("src=\"/_lib/katex/katex.min.js\""))
    #expect(katex.original == Data(page.utf8))

    // Something the app does not carry still says so, also next to KaTeX.
    for other in [
      "<script src=\"https://cdn.jsdelivr.net/npm/chart.js@2.9.4\"></script>",
      "<style>@import url(https://unpkg.com/katex@0.16.11/dist/katex.min.css);</style>",
    ] {
      let mixed = page.replacingOccurrences(of: "</head>", with: other + "</head>")
      #expect(try DocumentPreparer.prepare(.text(mixed)).requiresNetwork, "\(other)")
    }
  }

  /// The pieces are named, not the finished note: a test writes its arguments to the log,
  /// and one line of 2 MB held a GitHub job for almost two hours.
  @Test(
    "A large note is scanned in linear time",
    arguments: [
      ("katex <img src='data:image/png;base64,", "QUJD", 500_000, "'>"),
      ("katex ", "<a ", 100_000, ""),
      ("katex ", "<!-", 100_000, ""),
      ("", "<script></scripture>", 50_000, "katex"),
      ("<script src='https://cdn.jsdelivr.net/npm/chart.js@2", "/chart.js", 50_000, "'></script>"),
    ])
  func largeNote(start: String, piece: String, count: Int, end: String) {
    let html = start + String(repeating: piece, count: count) + end
    let began = ContinuousClock.now
    let isUnchanged = OfflineLibrary.localize(html) == html
    #expect(isUnchanged)
    #expect(ContinuousClock.now - began < .seconds(5))
  }

  // MARK: - The files themselves (carried by ReaderKit)

  static let folder = CorpusTests.directory.deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Packages/ReaderKit/Sources/ReaderKit/OfflineLibraries")

  @Test("Exactly the files in the folder are served")
  func servedFilesExist() throws {
    let found = try FileManager.default.subpathsOfDirectory(atPath: Self.folder.path())
      .filter { [".js", ".css", ".woff2"].contains(where: $0.hasSuffix) }
    #expect(!found.isEmpty)
    #expect(Set(found) == OfflineLibrary.fileNames)
    #expect(
      OfflineLibrary.fileNames.allSatisfy { OfflineLibrary.file(atPath: "/_lib/" + $0) != nil })
  }

  @Test("Every font the style sheet prefers is served")
  func styleSheetFontsAreServed() throws {
    let css = try String(
      contentsOf: Self.folder.appending(path: "katex/katex.min.css"), encoding: .utf8)
    let fonts = css.matches(of: /url\((fonts\/[^)]+\.woff2)\)/).map { String($0.output.1) }
    #expect(!fonts.isEmpty)
    for font in fonts {
      #expect(OfflineLibrary.file(atPath: "/_lib/katex/" + font) != nil, "\(font)")
    }
  }
}
