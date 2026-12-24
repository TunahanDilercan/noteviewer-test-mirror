import Foundation
import PDFKit
import Testing

/// Notes that ask a CDN for Chart.js or Tailwind work without the network, in the real
/// reader: its scheme, policy and content rules. (KaTeX: `FormulaNoteTests`.)
@MainActor
@Suite("Charts and styles without the network", .serialized)
struct CarriedLibraryTests {
  /// Notes everything the page was refused or failed at, before any script of the note runs.
  private static let watcher = """
    <head><script>
      window.problems = [];
      addEventListener('securitypolicyviolation',
        e => problems.push('policy ' + e.violatedDirective + ' ' + e.blockedURI));
      addEventListener('error',
        e => problems.push('error ' + (e.message || e.target.src || e.target.href)), true);
    </script>
    """

  private func open(_ html: String) async throws -> HostedReader {
    try #require(html.contains("<head>"), "the watcher needs a place")
    return try await HostedReader(
      html: html.replacingOccurrences(of: "<head>", with: Self.watcher))
  }

  private func open(sample name: String) async throws -> HostedReader {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "samples/corpus").appending(path: name)
    return try await open(String(contentsOf: file, encoding: .utf8))
  }

  /// Asks until the page answers as expected: scripts, styles and a chart's animation take
  /// their time, and the first page of a run waits for WebKit itself.
  private func expect(
    _ script: String, is expected: String, in reader: HostedReader,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async throws {
    var state = "no page"
    let deadline = Date.now.addingTimeInterval(90)
    while state != expected, Date.now < deadline {
      if let answer = try? await reader.webView?.answer(to: script) { state = answer }
      if state != expected { try await Task.sleep(for: .milliseconds(200)) }
    }
    let problems = try? await reader.webView?.answer(to: "JSON.stringify(window.problems)")
    #expect(state == expected, "problems: \(problems ?? "-")", sourceLocation: sourceLocation)
    #expect(problems == "[]", sourceLocation: sourceLocation)
  }

  /// "4 drawn": the version that answered, and whether the canvas has a picture on it.
  private static let chartState = """
    (() => {
      const canvas = document.querySelector('canvas');
      if (!window.Chart || !Chart.getChart(canvas)) return 'no chart';
      const data = canvas.getContext('2d').getImageData(0, 0, canvas.width, canvas.height).data;
      let filled = 0;
      for (let i = 3; i < data.length; i += 4) if (data[i]) filled++;
      return Chart.version.split('.')[0] + (filled > 500 ? ' drawn' : ' empty');
    })()
    """

  @Test("The chart of a note is drawn")
  func chartIsDrawn() async throws {
    let reader = try await open(sample: "en-chart-chartjs-cdn.html")
    defer { reader.close() }
    try await expect(Self.chartState, is: "4 drawn", in: reader)
  }

  /// Three bars of one size: blue, blue, red. `grid.drawBorder` is an option of version 3
  /// that 4 no longer has.
  private static func bars(width: Int, animation: String = "false") -> String {
    """
    <!DOCTYPE html><html><head><title>Bars</title><style>body { margin: 0 }</style>
    <script src="https://cdnjs.cloudflare.com/ajax/libs/Chart.js/3.9.1/chart.min.js"></script>
    </head><body><div style="width:\(width)px"><canvas id="c"></canvas></div><script>
    new Chart(document.getElementById('c'), {
      type: 'bar',
      data: { labels: ['a', 'b', 'c'], datasets: [{
        data: [5, 5, 5], backgroundColor: ['#0000ff', '#0000ff', '#ff0000'] }] },
      options: {
        animation: \(animation), plugins: { legend: { display: false } },
        scales: { y: { beginAtZero: true, grid: { drawBorder: false } } } },
    });
    </script></body></html>
    """
  }

  /// "Write on it" and the PDF use these pages. The bar on the right tells whether a chart
  /// wider than the paper loses its end: made on an iPad, it can be.
  @Test("A chart written for version 3 is whole on the page to write on", arguments: [340, 900])
  func chartIsOnThePage(width: Int) async throws {
    let reader = try await open(Self.bars(width: width))
    defer { reader.close() }
    try await expect(Self.chartState, is: "4 drawn", in: reader)

    let data = try #require(await reader.controller.pagedPDF(paper: .a4), "no page was drawn")
    let page = try #require(PDFDocument(data: data)?.page(at: 0))
    let pixels = try PagePixels(page)
    let blue = pixels.columns(with: PagePixels.blue)
    let red = pixels.columns(with: PagePixels.red)
    #expect(blue > 40, "the two blue bars")
    #expect(abs(2 * red - blue) <= blue / 5, "red \(red), blue \(blue): the red bar is cut")
  }

  /// Someone who taps Write at once must not get a half-drawn chart: that copy is kept.
  /// The bars grow from the bottom for longer than the page takes to load.
  @Test("A page taken right after loading shows the finished chart")
  func chartIsFinishedOnThePage() async throws {
    let finished = try await firstPage(of: Self.bars(width: 340))
    let early = try await firstPage(of: Self.bars(width: 340, animation: "{ duration: 1500 }"))
    let height = finished.rows(with: PagePixels.red)
    #expect(height > 40, "the finished bar")
    #expect(abs(early.rows(with: PagePixels.red) - height) <= 2, "the bar was still growing")
  }

  @Test("A page that fades in is on paper in full colour")
  func fadedContentIsOnThePage() async throws {
    let page = try await firstPage(
      of: """
        <!DOCTYPE html><html><head><title>Fade</title><style>
        @keyframes appear { from { opacity: 0 } }
        div { width: 100px; height: 100px; background: #ff0000; animation: appear 1.5s }
        </style></head><body><div></div></body></html>
        """)
    #expect(page.rows(with: PagePixels.red) > 40)
  }

  /// Drawings without a canvas, and content a script adds a moment later.
  @Test(
    "What a script draws or adds after loading is on paper",
    arguments: [
      """
      <svg width="300" height="300"><rect width="100" height="0" fill="#ff0000"/></svg><script>
      const bar = document.querySelector('rect');
      let start;
      requestAnimationFrame(function grow(time) {
        start ??= time;
        const height = Math.min(300, (time - start) / 5);
        bar.setAttribute('height', height);
        if (height < 300) requestAnimationFrame(grow);
      });
      </script>
      """,
      """
      <div style="width: 100px; background: #ff0000"></div><script>
      setTimeout(() => { document.querySelector('div').style.height = '300px'; }, 300);
      </script>
      """,
    ])
  func scriptedContentIsOnThePage(body: String) async throws {
    let still = """
      <!DOCTYPE html><html><head><title>Still</title></head><body>
      <div style="width: 100px; height: 300px; background: #ff0000"></div></body></html>
      """
    let scripted =
      "<!DOCTYPE html><html><head><title>Late</title></head><body>\(body)</body></html>"
    let height = try await firstPage(of: still).rows(with: PagePixels.red)
    let page = try await firstPage(of: scripted)
    #expect(height > 100)
    #expect(abs(page.rows(with: PagePixels.red) - height) <= 2)
  }

  /// A game never stops; its page is taken as it is, without a long wait.
  @Test("A page that never stops moving still becomes a page")
  func restlessPageIsTaken() async throws {
    let start = ContinuousClock.now
    let page = try await firstPage(
      of: """
        <!DOCTYPE html><html><head><title>Clock</title><style>
        @keyframes turn { to { transform: rotate(360deg) } }
        div { width: 100px; height: 100px; background: #ff0000; animation: turn 9s infinite }
        </style></head><body><div></div><canvas width="50" height="50"></canvas><script>
        const context = document.querySelector('canvas').getContext('2d');
        (function draw(time) {
          context.fillStyle = `hsl(${time / 10}, 50%, 50%)`;
          context.fillRect(0, 0, 50, 50);
          requestAnimationFrame(draw);
        })(0);
        </script></body></html>
        """)
    #expect(page.rows(with: PagePixels.red) > 40)
    #expect(ContinuousClock.now - start < .seconds(90))
  }

  /// The first page, asked for again and again from before the note has loaded.
  private func firstPage(of html: String) async throws -> PagePixels {
    let reader = try await open(html)
    defer { reader.close() }
    let deadline = ContinuousClock.now + .seconds(80)
    while ContinuousClock.now < deadline {
      if reader.webView?.url != nil, let data = await reader.controller.pagedPDF(paper: .a4) {
        return try PagePixels(try #require(PDFDocument(data: data)?.page(at: 0)))
      }
      try await Task.sleep(for: .milliseconds(20))
    }
    throw NoPage()
  }

  private struct NoPage: Error {}

  /// The layout, the note's own colour, and a class a script adds after a tap: the library
  /// has to notice that and make the style then.
  @Test("A Tailwind quiz has its look, also after an answer is tapped")
  func quizIsStyled() async throws {
    let reader = try await open(sample: "tr-quiz-tailwind-cdn.html")
    defer { reader.close() }
    let look = """
      [getComputedStyle(document.querySelector('main')).maxWidth,
       getComputedStyle(document.querySelector('h1')).color,
       getComputedStyle(document.getElementById('result')).display].join(' | ')
      """
    try await expect(look, is: "576px | rgb(11, 110, 99) | none", in: reader)

    _ = try await reader.webView?.answer(
      to: "document.querySelector('[data-right]').click(); 'tapped'")
    let answered = """
      [getComputedStyle(document.querySelector('[data-right]')).backgroundColor,
       getComputedStyle(document.getElementById('result')).display,
       document.getElementById('result').textContent].join(' | ')
      """
    try await expect(answered, is: "rgb(34, 197, 94) | block | Doğru!", in: reader)
  }

  @Test("Tailwind with plugins styles running text and fields")
  func pluginsWork() async throws {
    let reader = try await open(
      """
      <!DOCTYPE html><html><head><title>Plugins</title>
      <script src="https://cdn.tailwindcss.com?plugins=forms,typography"></script></head>
      <body><article class="prose"><h1>Title</h1></article><input type="text"></body></html>
      """)
    defer { reader.close() }
    let look = """
      [getComputedStyle(document.querySelector('h1')).fontSize,
       getComputedStyle(document.querySelector('input')).paddingLeft].join(' | ')
      """
    try await expect(look, is: "36px | 12px", in: reader)
  }

  @Test("Tailwind 4 reads the note's own theme")
  func version4Works() async throws {
    let reader = try await open(
      """
      <!DOCTYPE html><html><head><title>Four</title>
      <script src="https://cdn.jsdelivr.net/npm/@tailwindcss/browser@4"></script>
      <style type="text/tailwindcss">@theme { --color-brand: #0b6e63; }</style></head>
      <body><p class="bg-brand p-4">x</p></body></html>
      """)
    defer { reader.close() }
    let look = """
      (s => s.backgroundColor + ' | ' + s.paddingTop)(getComputedStyle(document.querySelector('p')))
      """
    try await expect(look, is: "rgb(11, 110, 99) | 16px", in: reader)
  }
}
