import WebKit

extension WKWebView {
  /// Whether the page still answers. Laying it out for paper waits for its process with
  /// no time limit, on the main thread: a page stuck in a script would freeze the app.
  /// Not a guard against a page that means to: it can answer here and get stuck in its
  /// `beforeprint` handler, which WebKit runs during that layout.
  func responds(within limit: Duration = .seconds(5)) async -> Bool {
    await finishes("return true", within: limit)
  }

  /// Waits until the page has stopped moving, so that paper shows it finished: a chart
  /// takes about a second to draw itself, and carried libraries add their styles after
  /// the page has loaded. The writing copy is kept, so a half-drawn chart would stay.
  /// A page that never stops (a game, a clock) is taken as it is after `limit`. A page
  /// with nothing that could move is not kept waiting.
  func settles(within limit: Duration = .seconds(3)) async {
    _ = await finishes(Self.untilStill, within: limit)
  }

  /// Three equal looks in a row: on a slow device two can fall before the first frame of a
  /// chart. Runs apart from the note's own scripts, which cannot change
  /// it, and reads nothing out: the app only learns that it ended.
  static let untilStill = """
    const mayChange = document.querySelector('canvas, script[src*="/_lib/"]') !== null;
    const isMoving = () => document.getAnimations().some(animation =>
      animation.playState === 'running' && animation.timeline === document.timeline
      && animation.effect && animation.effect.getComputedTiming().endTime !== Infinity);
    const picture = canvas => { try { return canvas.toDataURL(); } catch { return ''; } };
    const look = () => [
      document.documentElement.scrollHeight,
      ...Array.from(document.querySelectorAll('style'), style => style.textContent.length),
      ...Array.from(document.querySelectorAll('canvas'), picture),
    ].join();
    const end = performance.now() + 3000;
    let last = look();
    let equal = mayChange ? 0 : 2;
    while (performance.now() < end) {
      if (equal >= 2 && !isMoving()) return true;
      await new Promise(resolve => setTimeout(resolve, 200));
      const now = look();
      equal = now === last ? equal + 1 : 0;
      last = now;
    }
    return false;
    """

  /// Runs the body of an async function in the app's own script world.
  /// - Returns: whether it ended without an error within the limit.
  private func finishes(_ body: String, within limit: Duration) async -> Bool {
    await withCheckedContinuation { continuation in
      let reply = Reply(continuation)
      callAsyncJavaScript(body, arguments: [:], in: nil, in: .defaultClient) { result in
        reply.send((try? result.get()) != nil)
      }
      Task {
        try? await Task.sleep(for: limit)
        reply.send(false)
      }
    }
  }
}

/// Resumes once, with whichever answer comes first.
@MainActor
private final class Reply {
  private var continuation: CheckedContinuation<Bool, Never>?

  init(_ continuation: CheckedContinuation<Bool, Never>) {
    self.continuation = continuation
  }

  func send(_ answer: Bool) {
    continuation?.resume(returning: answer)
    continuation = nil
  }
}
