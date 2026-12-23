/// Serializes operations that change note files and records together.
///
/// Imports, deletes and launch reconciliation all run inside this lock, so reconciliation
/// (started again when a second iPad window opens) never sees an import or delete half
/// done and never purges its staging or trash folders (review finding 3).
///
/// Unlike plain actor isolation, the lock is held across `await`s inside the body.
/// FIFO order; not reentrant — never call `run` from inside a `run` body.
public actor StorageLock {
  private var isLocked = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  public init() {}

  /// Runs `body` while holding the lock.
  public func run<T: Sendable>(_ body: @Sendable () async -> T) async -> T {
    await acquire()
    let result = await body()
    release()
    return result
  }

  /// Runs a throwing `body` while holding the lock; the lock is released on error too.
  public func runThrowing<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
    await acquire()
    do {
      let result = try await body()
      release()
      return result
    } catch {
      release()
      throw error
    }
  }

  /// Callers waiting for the lock (tests use it to order concurrent work without sleeps).
  var waitingCount: Int { waiters.count }

  private func acquire() async {
    guard isLocked else {
      isLocked = true
      return
    }
    await withCheckedContinuation { continuation in waiters.append(continuation) }
  }

  private func release() {
    if waiters.isEmpty {
      isLocked = false
    } else {
      // Ownership passes straight to the next waiter; `isLocked` stays true.
      waiters.removeFirst().resume()
    }
  }
}
