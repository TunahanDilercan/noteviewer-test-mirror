import Testing

@testable import Core

@Suite("DependencyScanner")
struct DependencyScannerTests {
  @Test("Finds CDN libraries, fonts, images and module imports")
  func cdnSite() throws {
    let deps = DependencyScanner.scan(Fixtures.cdnSite)
    let libraries = Set(deps.compactMap(\.library))
    #expect(libraries.isSuperset(of: [.katex, .tailwind, .chartjs, .googleFonts]))
    #expect(deps.contains { $0.kind == .image && $0.url == "https://example.com/diagram.svg" })
    #expect(deps.contains { $0.kind == .script && $0.host == "esm.sh" })
    #expect(DependencyScanner.requiresNetwork(deps))
  }

  @Test("What is missing is told by library name, and only that there is something else")
  func missingContent() {
    let missing = DependencyScanner.missingContent(
      in: """
        <script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>
        <img src="https://example.com/a.png"><img src="local.png">
        """)
    #expect(missing == MissingContent(libraries: [.mermaid], hasOther: true))
    #expect(
      DependencyScanner.missingContent(in: "<img src='local.png'>")
        == MissingContent(libraries: [], hasOther: false))
  }

  @Test("Ignores data URIs, anchors and preconnect hints")
  func ignoresNonDependencies() {
    let urls = DependencyScanner.scan(Fixtures.cdnSite).map(\.url)
    #expect(!urls.contains { $0.hasPrefix("data:") })
    #expect(!urls.contains("#q1"))
    #expect(!urls.contains("https://fonts.googleapis.com"))
  }

  @Test("Protocol-relative URLs get https and duplicates are removed")
  func normalisesAndDeduplicates() {
    let chart = DependencyScanner.scan(Fixtures.cdnSite).filter { $0.library == .chartjs }
    #expect(chart.count == 1)
    #expect(chart.first?.url == "https://cdn.jsdelivr.net/npm/chart.js")
    #expect(chart.first?.host == "cdn.jsdelivr.net")
  }

  @Test("Relative files are reported as missing, not remote")
  func relativeFiles() throws {
    let style = try #require(
      DependencyScanner.scan(Fixtures.cdnSite).first { $0.url == "style.css" })
    #expect(!style.isRemote)
    #expect(style.kind == .stylesheet)
  }

  @Test("Self-contained notes have no dependencies")
  func offlineNote() {
    let deps = DependencyScanner.scan(Fixtures.quizSite)
    #expect(deps.isEmpty)
    #expect(!DependencyScanner.requiresNetwork(deps))
  }

  @Test(
    "Library detection by URL",
    arguments: [
      ("https://cdn.jsdelivr.net/npm/mathjax@3/es5/tex-mml-chtml.js", KnownLibrary.mathjax),
      ("https://unpkg.com/@babel/standalone/babel.min.js", .babel),
      ("https://unpkg.com/react@18/umd/react.production.min.js", .react),
      ("https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js", .mermaid),
      ("https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.0/css/all.min.css", .fontAwesome),
    ]
  )
  func detection(url: String, expected: KnownLibrary) {
    #expect(KnownLibrary.detect(in: url) == expected)
  }
}
