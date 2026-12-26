import Core
import PDFKit
import ReaderKit
import Testing
import UIKit
import WebKit

/// Temporary: pictures of printed pages, to look at.
@MainActor
@Suite("Paper pictures")
struct PaperPictureTests {
  @Test(arguments: ["words", "tr", "be", "ja", "ar"])
  func picture(name: String) async throws {
    let words = """
      <!DOCTYPE html><html lang="tr"><body style="font:40px system-ui"><p>bir iki <b>bilgi</b> \u{131}\u{15F}\u{131}k \u{130}zmir</p>
      <p style="text-transform:uppercase">istanbul \u{131}rmak</p></body></html>
      """
    let html = name == "words" ? words : try SampleNote(language: name).html
    let scene = try #require(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
    window.addSubview(webView)
    window.isHidden = false
    defer { window.isHidden = true }
    webView.loadHTMLString(SandboxPreparer.prepare(html), baseURL: nil)
    try await Task.sleep(for: .seconds(3))
    let controller = ReaderController()
    controller.attach(webView)
    let data = try #require(await controller.pagedPDF(paper: .a4))
    let document = try #require(PDFDocument(data: data))
    for index in 0..<document.pageCount {
      let page = try #require(document.page(at: index))
      let picture = page.thumbnail(of: CGSize(width: 900, height: 1273), for: .mediaBox)
      Attachment.record(try #require(picture.pngData()), named: "paper-\(name)-\(index + 1).png")
    }
  }
}
