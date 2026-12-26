#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Shared sample documents. `quizSite` is the webapp test fixture
/// (`C:\FilesHan\Note\test\core\site\site_document_test.dart`).
enum Fixtures {
  static let quizSite = """
    <!DOCTYPE html>
    <html lang="tr">
    <head>
      <title>Hücre Bölünmesi</title>
      <style>body { font-family: sans-serif; } .q { color: red; }</style>
    </head>
    <body>
      <h1>Mitoz ve Mayoz</h1>
      <p>Hücre bölünmesi iki türlüdür.</p>
      <table><tr><td>Mitoz</td><td>2n</td></tr></table>
      <section class="quiz"><button onclick="check()">Kontrol et</button></section>
      <script>function check() { localStorage.setItem('score', '3'); }</script>
    </body>
    </html>
    """

  /// A typical CDN-heavy AI page (Claude/ChatGPT style).
  static let cdnSite = """
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <link rel="preconnect" href="https://fonts.googleapis.com">
      <link href="https://fonts.googleapis.com/css2?family=Inter&display=swap" rel="stylesheet">
      <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css">
      <link rel="stylesheet" href="style.css">
      <script src="https://cdn.tailwindcss.com"></script>
      <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"></script>
      <script src="//cdn.jsdelivr.net/npm/chart.js"></script>
      <script src="//cdn.jsdelivr.net/npm/chart.js"></script>
      <style>@import url('https://fonts.googleapis.com/css2?family=Fira+Code');
        .bg { background: url("https://example.com/bg.png"); }</style>
    </head>
    <body>
      <img src="data:image/png;base64,iVBORw0KGgo=" alt="">
      <img src="https://example.com/diagram.svg" alt="Diagram">
      <a href="#q1">Question 1</a>
      <script type="module">import confetti from "https://esm.sh/canvas-confetti@1";</script>
    </body>
    </html>
    """
}

/// Processor time `work` took on this thread. Unlike a clock on the wall it does not grow
/// when other tests, or other programs, keep the machine busy.
func processorTime(of work: () -> Void) -> Duration {
  func now() -> Duration {
    var time = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
    return .seconds(Int(time.tv_sec)) + .nanoseconds(Int(time.tv_nsec))
  }
  let start = now()
  work()
  return now() - start
}
