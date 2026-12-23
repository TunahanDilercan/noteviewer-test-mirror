import Testing

@testable import Core

@Suite("Where the reader was before a crash")
struct LastOffsetTests {
  private let start = ContinuousClock.now

  @Test("WebKit's jump to the top right before the news is not the reader's")
  func resetIsIgnored() {
    var last = LastOffset()
    last.moved(to: 0, at: start)
    last.moved(to: 5000, at: start + .seconds(10))
    #expect(last.beforeCrash(at: start + .seconds(20)) == 5000)
    last.moved(to: 0, at: start + .seconds(30))
    #expect(last.beforeCrash(at: start + .seconds(30) + .milliseconds(50)) == 5000)
  }

  @Test("A reader who went back to the top stays there", arguments: [0.0, -60.0])
  func topIsAPlace(top: Double) {
    var last = LastOffset()
    last.moved(to: 5000, at: start)
    last.moved(to: top, at: start + .seconds(5))
    last.moved(to: top, at: start + .seconds(30))
    #expect(last.beforeCrash(at: start + .seconds(31)) == 0)
  }

  @Test("A page that never moved was at the top")
  func neverMoved() {
    #expect(LastOffset().beforeCrash(at: start) == 0)
  }
}
