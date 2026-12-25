import Foundation

/// Checks `condition` every 0.2 s while the run loop keeps going (UI updates, listener
/// callbacks), until it holds or `timeout` passes.
enum Poll {
  static func until(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
    let deadline = Date.now.addingTimeInterval(timeout)
    while Date.now < deadline {
      if condition() { return true }
      RunLoop.current.run(until: Date.now.addingTimeInterval(0.2))
    }
    return condition()
  }
}
