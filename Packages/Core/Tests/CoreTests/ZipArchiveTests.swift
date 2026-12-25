import Foundation
import Testing

@testable import Core

/// The backup's container: made here and opened anywhere, and safe to read when it was
/// damaged or made by someone else.
@Suite("ZIP archive")
struct ZipArchiveTests {
  private let url = FileManager.default.temporaryDirectory
    .appending(path: "ZipArchiveTests-\(UUID().uuidString).zip")

  private func archive(_ files: [(String, Data)]) throws -> Data {
    defer { try? FileManager.default.removeItem(at: url) }
    let writer = try ZipWriter(url: url)
    for (name, data) in files { try writer.add(name, data) }
    try writer.finish()
    return try Data(contentsOf: url)
  }

  private func reader(_ data: Data) throws -> ZipReader {
    defer { try? FileManager.default.removeItem(at: url) }
    try data.write(to: url)
    return try ZipReader(url: url)
  }

  @Test("What goes in comes out, byte for byte")
  func roundTrip() throws {
    let large = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    let zip = try reader(
      archive([("notes.json", Data("{}".utf8)), ("a/ö.html", large), ("empty", Data())]))
    #expect(zip.names == ["notes.json", "a/ö.html", "empty"])
    #expect(try zip.data("a/ö.html") == large)
    #expect(try zip.data("empty") == Data())
    #expect(try zip.data("missing") == nil)
  }

  /// Small numbers stand in for 4 GB; the records are the same.
  @Test("A library too large for plain ZIP is written and read back", arguments: [0, 1, 40, 200])
  func large(limit: UInt64) throws {
    defer { try? FileManager.default.removeItem(at: url) }
    let files = (0..<5).map { ("note-\($0)", Data(repeating: UInt8($0), count: 30)) }
    let writer = try ZipWriter(url: url, limit: limit)
    for (name, data) in files { try writer.add(name, data) }
    try writer.finish()
    let zip = try ZipReader(url: url)
    #expect(zip.names.count == 5)
    for (name, data) in files { #expect(try zip.data(name) == data) }

    let whole = try Data(contentsOf: url)
    for position in whole.indices {
      var changed = whole
      changed[position] = .max
      guard let zip = try? reader(changed) else { continue }
      for name in zip.names { _ = try? zip.data(name) }
    }
  }

  @Test("An archive without files is still one")
  func noFiles() throws {
    #expect(try reader(archive([])).names.isEmpty)
  }

  @Test("The checksum is the one every ZIP tool uses")
  func checksum() {
    #expect(CRC32.checksum(of: Data("123456789".utf8)) == 0xCBF4_3926)
  }

  @Test("An uncompressed archive from another tool, with a comment, can be read")
  func otherTool() throws {
    let zip = try reader(try #require(Data(base64Encoded: Self.stored)))
    #expect(try zip.data("a/ö.txt") == Data("Merhaba".utf8))
    #expect(try zip.data("b.bin") == Data([0, 1, 2, 3, 4]))
  }

  @Test("A compressed archive is refused, not misread")
  func compressed() throws {
    let data = try #require(Data(base64Encoded: Self.deflated))
    #expect(throws: ZipError.unsupported) { try reader(data) }
  }

  @Test("Other files are no archives", arguments: ["", "<!DOCTYPE html><html></html>"])
  func notAnArchive(text: String) {
    #expect(throws: ZipError.notAnArchive) { try reader(Data(text.utf8)) }
  }

  @Test("A changed byte in a file is noticed")
  func damagedContent() throws {
    var data = try archive([("a", Data("handwriting".utf8))])
    let position = try #require(data.range(of: Data("handwriting".utf8))).lowerBound
    data[position] ^= 1
    let zip = try reader(data)
    #expect(throws: ZipError.damaged) { try zip.data("a") }
  }

  @Test("A file larger than wanted is not read")
  func limit() throws {
    let zip = try reader(archive([("a", Data("handwriting".utf8))]))
    #expect(throws: ZipError.tooLarge) { try zip.data("a", limit: 10) }
    #expect(try zip.data("a", limit: 11)?.count == 11)
  }

  @Test("No cut-off or changed archive crashes the reader")
  func hostileBytes() throws {
    let whole = try archive([("a", Data("one".utf8)), ("b", Data("two".utf8))])
    for length in 0..<whole.count {
      #expect(throws: ZipError.self) { try reader(whole.prefix(length)) }
    }
    for position in whole.indices {
      for value in [UInt8.min, .max] {
        var changed = whole
        changed[position] = value
        guard let zip = try? reader(changed) else { continue }
        for name in zip.names { _ = try? zip.data(name) }
      }
    }
  }

  private static let stored =
    "UEsDBBQAAAgAALtmmV2RwGK5BwAAAAcAAAAIAAAAYS/Dti50eHRNZXJoYWJhUEsDBBQAAAAAALtmmV3M01pRBQAA"
    + "AAUAAAAFAAAAYi5iaW4AAQIDBFBLAQIUABQAAAgAALtmmV2RwGK5BwAAAAcAAAAIAAAAAAAAAAAAAACAAQAAAABh"
    + "L8O2LnR4dFBLAQIUABQAAAAAALtmmV3M01pRBQAAAAUAAAAFAAAAAAAAAAAAAACAAS0AAABiLmJpblBLBQYAAAAA"
    + "AgACAGkAAABVAAAABABub3Rl"
  private static let deflated =
    "UEsDBBQAAAAIALtmmV2PXQ5eBgAAAGQAAAABAAAAYauooD0AAFBLAQIUABQAAAAIALtmmV2PXQ5eBgAAAGQAAAAB"
    + "AAAAAAAAAAAAAACAAQAAAABhUEsFBgAAAAABAAEALwAAACUAAAAAAA=="
}
