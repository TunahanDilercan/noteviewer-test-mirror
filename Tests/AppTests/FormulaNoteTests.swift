import Foundation
import Testing

/// A formula note opens without the network: the bundled KaTeX reaches the page through
/// the reader's own scheme, policy and content rules.
@MainActor
@Suite("Formulas without the network")
struct FormulaNoteTests {
  private static let base = "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist"
  private static let page = """
    <!DOCTYPE html><html><head><meta charset="utf-8"><title>Formel</title>
    <script>
      window.problems = [];
      addEventListener('securitypolicyviolation',
        e => problems.push('policy ' + e.violatedDirective + ' ' + e.blockedURI));
      addEventListener('error',
        e => problems.push('error ' + (e.message || e.target.src || e.target.href)), true);
    </script>
    <link rel="stylesheet" href="\(base)/katex.min.css" integrity="sha384-x" crossorigin>
    <script defer src="\(base)/katex.min.js"></script>
    <script defer src="\(base)/contrib/auto-render.min.js"
      onload="renderMathInElement(document.body)"></script>
    </head><body><p>\\( x = \\frac{-b}{2a} \\)</p></body></html>
    """

  @Test("The formula is drawn, with KaTeX's own font")
  func formulaIsDrawn() async throws {
    // In a window: WebKit loads a font when the page is laid out, and a web view that is
    // in no window may never be.
    let reader = try await HostedReader(html: Self.page)
    defer { reader.close() }

    // "<formulas> <status of the font>", so a failure says which part is missing.
    let script = """
      (() => {
        const fonts = [...document.fonts]
          .filter(f => f.family.includes('KaTeX_Main')).map(f => f.status);
        return document.querySelectorAll('.katex').length + ' '
          + (fonts.includes('loaded') ? 'loaded' : fonts[0] ?? 'no font');
      })()
      """
    var state = "no page"
    // The first page of the run: WebKit itself still has to start.
    let deadline = Date.now.addingTimeInterval(90)
    while state != "1 loaded", Date.now < deadline {
      try await Task.sleep(for: .milliseconds(200))
      if let answer = try? await reader.webView?.answer(to: script) { state = answer }
    }
    // What came and what did not, for the failure message.
    let details = try? await reader.webView?.answer(
      to: """
        JSON.stringify({
          page: location.href, ready: document.readyState, katex: typeof window.katex,
          sheets: document.styleSheets.length, problems: window.problems,
          files: performance.getEntriesByType('resource').map(e => e.name),
        })
        """)
    #expect(state == "1 loaded", "\(details ?? "no answer"), events: \(reader.events)")
  }
}
