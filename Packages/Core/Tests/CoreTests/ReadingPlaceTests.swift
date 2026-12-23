import Testing

@testable import Core

@Suite("Reading place")
struct ReadingPlaceTests {
  @Test(
    "The writing view opens at the share of the note already read",
    arguments: [(0.0, 0), (999, 0), (1000, 1), (4500, 4), (8900, 8)])
  func pageForOffset(offset: Double, page: Int) throws {
    let place = try #require(
      ReadingPlace(offset: offset, viewportHeight: 800, contentHeight: 10_000))
    #expect(place.page(of: 10) == page)
  }

  @Test("Scrolled to the very end is the last page, even when a screen shows several")
  func endOfNote() throws {
    let place = try #require(
      ReadingPlace(offset: 6000, viewportHeight: 4000, contentHeight: 10_000))
    #expect(place.page(of: 10) == 9)
  }

  @Test("A note that fits on the screen opens on page 1")
  func shortNote() throws {
    let place = try #require(ReadingPlace(offset: 0, viewportHeight: 900, contentHeight: 900))
    #expect(place.page(of: 2) == 0)
  }

  @Test("Overscroll and bad numbers stay inside the note")
  func outOfRange() throws {
    let bounced = try #require(
      ReadingPlace(offset: -60, viewportHeight: 800, contentHeight: 4000))
    #expect(bounced.page(of: 5) == 0)
    let past = try #require(ReadingPlace(offset: 9000, viewportHeight: 800, contentHeight: 4000))
    #expect(past.page(of: 5) == 4)
    #expect(past.page(of: 0) == 0)
    #expect(ReadingPlace(offset: 10, viewportHeight: 800, contentHeight: 0) == nil)
    #expect(ReadingPlace(offset: .nan, viewportHeight: 800, contentHeight: 4000) == nil)
    #expect(ReadingPlace(page: 5, pageCount: 5) == nil)
    #expect(ReadingPlace(page: -1, pageCount: 5) == nil)
  }

  @Test("Going to a page and back lands on the same page, for any length")
  func roundTrip() throws {
    for pageCount in [1, 2, 3, 7, 49, 300, 1270] {
      for page in 0..<pageCount {
        let place = try #require(ReadingPlace(page: page, pageCount: pageCount))
        #expect(place.page(of: pageCount) == page)
      }
    }
  }

  @Test(
    "Still the same page after the scroll view rounded the offset to its pixels",
    arguments: [2.0, 3])
  func roundTripThroughPixels(scale: Double) throws {
    for contentHeight in stride(from: 9000.0, to: 9400, by: 1 / scale) {
      for page in 0..<20 {
        let place = try #require(ReadingPlace(page: page, pageCount: 23))
        let offset = place.offset(viewportHeight: 300, contentHeight: contentHeight)
        let rounded = (offset * scale).rounded(.down) / scale
        let back = try #require(
          ReadingPlace(offset: rounded, viewportHeight: 300, contentHeight: contentHeight))
        #expect(back.page(of: 23) == page, "\(contentHeight)")
      }
    }
  }

  @Test("The offset never scrolls past the end")
  func offsetIsReachable() throws {
    let place = try #require(ReadingPlace(page: 9, pageCount: 10))
    #expect(place.offset(viewportHeight: 800, contentHeight: 10_000) == 9000)
    #expect(place.offset(viewportHeight: 4000, contentHeight: 10_000) == 6000)
    #expect(place.offset(viewportHeight: 900, contentHeight: 500) == 0)
  }
}

@Suite("Writing places")
struct WritingPlacesTests {
  private let pageCount = 10

  private func at(_ page: Double) -> ReadingPlace { ReadingPlace(fraction: page / 10) }

  @Test("Opens where the student was reading; a note first opens on its writing")
  func opening() {
    var places = WritingPlaces()
    #expect(places.open(reading: at(4.6), lastWrittenPage: nil, pageCount: pageCount) == 4)
    places = WritingPlaces()
    #expect(places.open(reading: at(2), lastWrittenPage: 7, pageCount: pageCount) == 7)
    places = WritingPlaces()
    #expect(places.open(reading: nil, lastWrittenPage: nil, pageCount: pageCount) == 0)
    places = WritingPlaces()
    #expect(places.open(reading: nil, lastWrittenPage: 12, pageCount: pageCount) == 9)
  }

  @Test("Back without turning the page: the live page is left alone")
  func returningFromSamePage() {
    var places = WritingPlaces()
    _ = places.open(reading: at(4.6), lastWrittenPage: nil, pageCount: pageCount)
    #expect(
      places.close(
        currentPage: 5, visiblePages: [4, 5], reading: at(4.6), pageCount: pageCount) == nil)
    // Straight back to writing: the page that was on screen.
    #expect(places.open(reading: at(4.6), lastWrittenPage: 4, pageCount: pageCount) == 5)
  }

  @Test("Back from another page: the live page goes there, and there and back is stable")
  func returningFromAnotherPage() {
    var places = WritingPlaces()
    _ = places.open(reading: at(1), lastWrittenPage: nil, pageCount: pageCount)
    let target = places.close(
      currentPage: 6, visiblePages: [6], reading: at(1), pageCount: pageCount)
    #expect(target == at(6))
    places.settled(reading: at(6))
    #expect(places.open(reading: at(6), lastWrittenPage: 6, pageCount: pageCount) == 6)
  }

  @Test("Wrote on page 3, read on to page 7: Write On opens page 7, not page 3")
  func readingOnWins() {
    var places = WritingPlaces()
    _ = places.open(reading: at(3), lastWrittenPage: nil, pageCount: pageCount)
    _ = places.close(currentPage: 3, visiblePages: [3], reading: at(3), pageCount: pageCount)
    #expect(places.open(reading: at(7.2), lastWrittenPage: 3, pageCount: pageCount) == 7)
  }

  @Test("The live page cannot scroll as far as the last pages: going back keeps the page")
  func clampedAtEnd() {
    var places = WritingPlaces()
    _ = places.open(reading: at(0), lastWrittenPage: nil, pageCount: pageCount)
    _ = places.close(currentPage: 8, visiblePages: [8], reading: at(0), pageCount: pageCount)
    // It stopped at its end, which measures as the last page.
    places.settled(reading: at(10))
    #expect(places.open(reading: at(10), lastWrittenPage: 8, pageCount: pageCount) == 8)
  }

  @Test("Short visits, one page further each time: the live page follows, it never drifts")
  func visitsDoNotDrift() {
    var places = WritingPlaces()
    var reading = at(4.6)
    var shown = places.open(reading: reading, lastWrittenPage: nil, pageCount: pageCount)
    #expect(shown == 4)
    for _ in 0..<4 {
      let next = shown + 1
      if let target = places.close(
        currentPage: next, visiblePages: [shown, next], reading: reading, pageCount: pageCount)
      {
        reading = target
        places.settled(reading: target)
      }
      shown = places.open(reading: reading, lastWrittenPage: nil, pageCount: pageCount)
      #expect(shown == next, "back to the page that was on screen")
      #expect(abs(reading.page(of: pageCount) - shown) <= 1, "the live page is at most a page off")
    }
  }

  @Test("Reading on in small steps, with a look at the writing view each time, adds up")
  func smallStepsAddUp() throws {
    var places = WritingPlaces()
    var opened = 0
    for step in 0...10 {
      let reading = try #require(
        ReadingPlace(
          offset: 2000 + Double(step) * 40, viewportHeight: 800, contentHeight: 10_000))
      opened = places.open(reading: reading, lastWrittenPage: nil, pageCount: 100)
      #expect(abs(opened - reading.page(of: 100)) <= 1)
      let target = places.close(
        currentPage: opened, visiblePages: [opened], reading: reading, pageCount: 100)
      #expect(target == nil)
    }
    #expect(opened >= 23)
  }

  @Test("Left before the live page loaded: once it has, going back keeps the page")
  func leftBeforeTheLivePageLoaded() {
    var places = WritingPlaces()
    #expect(places.open(reading: nil, lastWrittenPage: 8, pageCount: pageCount) == 8)
    #expect(
      places.close(currentPage: 8, visiblePages: [8], reading: nil, pageCount: pageCount) == nil)
    places.settled(reading: at(2))
    #expect(places.open(reading: at(2), lastWrittenPage: 8, pageCount: pageCount) == 8)
  }

  @Test("Opened on its writing while the live page was loading")
  func openedBeforeTheLivePageLoaded() {
    var places = WritingPlaces()
    #expect(places.open(reading: nil, lastWrittenPage: 8, pageCount: pageCount) == 8)
    #expect(
      places.close(currentPage: 8, visiblePages: [8], reading: at(2), pageCount: pageCount)
        == nil)
    #expect(places.open(reading: at(2), lastWrittenPage: 8, pageCount: pageCount) == 8)
    #expect(places.close(currentPage: nil, visiblePages: [], reading: nil, pageCount: 0) == nil)
  }
}
