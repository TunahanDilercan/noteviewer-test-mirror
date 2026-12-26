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
  @Test(arguments: ["tr", "de", "my"])
  func picture(name: String) async throws {
    let html = try SampleNote(language: name).solved(wrongly: true)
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
