import Foundation
import Testing

@testable import Core

@Suite("SandboxPreparer")
struct SandboxPreparerTests {
  @Test("CSP comes before the document's first style and script; DOCTYPE stays first")
  func cspComesFirst() throws {
    let out = SandboxPreparer.prepare(Fixtures.quizSite)
    let csp = try #require(out.range(of: "Content-Security-Policy"))
    let style = try #require(out.range(of: "<style>body"))
    let script = try #require(out.range(of: "function check"))
    #expect(csp.lowerBound < style.lowerBound)
    #expect(csp.lowerBound < script.lowerBound)
    #expect(out.hasPrefix("<!DOCTYPE html>"))
  }

  @Test("Offline policy closes network, forms, frames and remote images")
  func offlinePolicy() {
    let csp = SandboxPolicy.offline.contentSecurityPolicy
    #expect(csp.contains("default-src 'none'"))
    #expect(csp.contains("connect-src 'none'"))
    #expect(csp.contains("form-action 'none'"))
    #expect(csp.contains("frame-src 'none'"))
    #expect(csp.contains("img-src data: blob: note:"))
    #expect(!csp.contains("http"))
  }

  @Test("Allowed library origins only apply to scripts, styles and fonts")
  func allowedOrigins() throws {
    let policy = SandboxPolicy(
      localSchemes: ["note"], allowedLibraryOrigins: ["https://cdn.jsdelivr.net"])
    let directives = policy.contentSecurityPolicy.split(separator: ";").map {
      $0.trimmingCharacters(in: .whitespaces)
    }
    func directive(_ name: String) throws -> String {
      try #require(directives.first { $0.hasPrefix(name + " ") })
    }
    #expect(try directive("script-src").contains("https://cdn.jsdelivr.net"))
    #expect(try directive("style-src").contains("https://cdn.jsdelivr.net"))
    #expect(try directive("font-src").contains("https://cdn.jsdelivr.net"))
    #expect(try !directive("img-src").contains("jsdelivr"))
    #expect(try directive("connect-src") == "connect-src 'none'")
  }

  @Test("Adds a viewport only when missing")
  func viewportOnce() {
    #expect(SandboxPreparer.prepare(Fixtures.quizSite).contains("name=\"viewport\""))
    let withViewport =
      "<!DOCTYPE html><head><meta name=\"viewport\" content=\"width=device-width\"></head>"
    let out = SandboxPreparer.prepare(withViewport)
    #expect(out.components(separatedBy: "name=\"viewport\"").count == 2)
  }

  @Test("Without DOCTYPE the prefix goes first; BOM is removed")
  func prefixFirstWithoutDoctype() {
    let out = SandboxPreparer.prepare("\u{FEFF}<html><body>x</body></html>")
    #expect(out.hasPrefix("<meta charset=\"utf-8\">"))
    #expect(!out.contains("\u{FEFF}"))
  }

  @Test("The original markup is kept intact after the prefix")
  func keepsOriginal() {
    let out = SandboxPreparer.prepare(Fixtures.quizSite)
    let body = Fixtures.quizSite.replacingOccurrences(of: "<!DOCTYPE html>", with: "")
    #expect(out.hasSuffix(body))
  }

  @Test("Render copies carry their version; older copies are recognised as stale")
  func versionMarker() {
    let out = SandboxPreparer.prepare(Fixtures.quizSite)
    #expect(SandboxPreparer.isCurrent(head: String(out.prefix(1024))))
    let version1 = out.replacingOccurrences(of: SandboxPreparer.marker, with: "")
    #expect(!SandboxPreparer.isCurrent(head: String(version1.prefix(1024))))
  }

  @Test("Diagrams and headings are not cut at a page break, only when printing")
  func printRuleKeepsDiagramsWhole() throws {
    let out = SandboxPreparer.prepare(Fixtures.quizSite)
    #expect(out.contains("<style media=\"print\">"))
    #expect(out.contains("break-inside:avoid"))
    #expect(out.contains("h1,h2,h3,h4,h5,h6{break-inside:avoid}"))
    // The rule comes before the note's own styles, so the note can override it.
    let rule = try #require(out.range(of: SandboxPreparer.printRule))
    let noteStyle = try #require(out.range(of: "<style>"))
    #expect(rule.lowerBound < noteStyle.lowerBound)
  }

  @Test("Turkish letters stay letters in a PDF; the page on screen is left alone")
  func turkishTextInPDF() throws {
    let out = SandboxPreparer.prepare(Fixtures.quizSite)
    let rule =
      ":lang(tr){-webkit-locale:\"tr-Cyrl\"}:lang(az){-webkit-locale:\"az-Cyrl\"}"
      + ":lang(bg),:lang(sr){-webkit-locale:auto}"
    #expect(SandboxPreparer.printRule.contains(rule))
    #expect(out.components(separatedBy: "-webkit-locale").count == 4, "only in the print rule")
  }
}
