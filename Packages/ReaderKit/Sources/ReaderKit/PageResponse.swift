import WebKit

extension WKWebView {
  /// Whether the page still answers. Laying it out for paper waits for its process with
  /// no time limit, on the main thread: a page stuck in a script would freeze the app.
  /// Not a guard against a page that means to: it can answer here and get stuck in its
  /// `beforeprint` handler, which WebKit runs during that layout.
  func responds(within limit: Duration = .seconds(5)) async -> Bool {
    await withCheckedContinuation { continuation in
      let reply = Reply(continuation)
      evaluateJavaScript("1", in: nil, in: .defaultClient) { result in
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
