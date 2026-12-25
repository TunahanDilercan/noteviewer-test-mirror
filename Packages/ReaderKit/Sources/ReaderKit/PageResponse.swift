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
  /// A page that never stops (a game) is taken as it is after `limit`. A page with
  /// nothing that could move is not kept waiting.
  func settles(within limit: Duration = .seconds(3)) async {
    _ = await finishes(Self.untilStill, within: limit)
  }

  /// A page is still when nothing in it changed for 400 ms: no element, no canvas picture,
  /// no animation that ends. One without scripts only has its animations to wait for.
  /// Runs apart from the note's own scripts, which cannot change it, and reads nothing
  /// out: the app only learns that it ended.
  static let untilStill = """
    const isMoving = () => document.getAnimations().some(animation =>
      animation.playState === 'running' && animation.timeline === document.timeline
      && animation.effect && animation.effect.getComputedTiming().endTime !== Infinity);
    const picture = canvas => { try { return canvas.toDataURL(); } catch { return ''; } };
    const pictures = () => Array.from(document.querySelectorAll('canvas'), picture).join();
    const quiet = document.querySelector('script') ? 400 : 0;
    const end = performance.now() + 3000;
    let changed = performance.now();
    let last = pictures();
    const observer = new MutationObserver(() => { changed = performance.now(); });
    observer.observe(document, {
      attributes: true, characterData: true, childList: true, subtree: true });
    try {
      while (performance.now() < end) {
        const now = pictures();
        if (now !== last || isMoving()) changed = performance.now();
        else if (performance.now() - changed >= quiet) return true;
        last = now;
        await new Promise(resolve => setTimeout(resolve, 100));
      }
      return false;
    } finally {
      observer.disconnect();
    }
    """

  /// Runs the body of an async function in the app's own script world.
  /// - Returns: whether it ended without an error within the limit.
  func finishes(_ body: String, within limit: Duration) async -> Bool {
    await withCheckedContinuation { continuation in
      let reply = Reply<Bool>(continuation)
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
final class Reply<Answer: Sendable> {
  private var continuation: CheckedContinuation<Answer, Never>?

  init(_ continuation: CheckedContinuation<Answer, Never>) {
    self.continuation = continuation
  }

  func send(_ answer: Answer) {
    continuation?.resume(returning: answer)
    continuation = nil
  }
}
