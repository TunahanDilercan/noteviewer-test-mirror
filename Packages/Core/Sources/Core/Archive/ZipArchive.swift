import Foundation

public enum ZipError: Error, Equatable, Sendable {
  /// Not a ZIP file, or one that ends too early.
  case notAnArchive
  /// The contents do not match what the file says about them.
  case damaged
  /// Compressed, encrypted or with a single file over 4 GB: nothing `ZipWriter` makes.
  case unsupported
  /// More than the caller wants to have in memory.
  case tooLarge
}

/// Writes files one after another into a ZIP that every system can open. Nothing is
/// compressed: handwriting and PDFs barely get smaller, and reading back stays simple.
/// One file at a time is in memory, never the whole archive. A large library needs more
/// than 4 GB or 65,535 files; then the archive gets the ZIP64 records for that.
public final class ZipWriter {
  private struct Entry {
    let name: Data
    let checksum: UInt32
    let size: UInt32
    let offset: UInt64
  }

  /// From here on ZIP64 is needed; smaller in tests.
  private let limit: UInt64
  private let handle: FileHandle
  private var entries: [Entry] = []
  private var offset: UInt64 = 0

  /// Creates the file; an existing one is replaced.
  public convenience init(url: URL) throws {
    try self.init(url: url, limit: UInt64(UInt32.max))
  }

  init(url: URL, limit: UInt64) throws {
    self.limit = limit
    try Data().write(to: url)
    handle = try FileHandle(forWritingTo: url)
  }

  public func add(_ name: String, _ data: Data) throws {
    guard let size = UInt32(exactly: data.count), size < .max,
      name.utf8.count <= Int(UInt16.max)
    else { throw ZipError.unsupported }
    let entry = Entry(
      name: Data(name.utf8), checksum: CRC32.checksum(of: data), size: size, offset: offset)
    var header = ZipFormat.localSignature.bytes
    header += ZipFormat.version.bytes
    header += common(entry, extraSize: 0)
    header += entry.name
    try write(header)
    try write(data)
    entries.append(entry)
  }

  /// Writes the list of files; without it the archive cannot be opened.
  public func finish() throws {
    let start = offset
    for entry in entries {
      let isFar = entry.offset >= limit
      let extra = isFar ? ZipFormat.largeExtra.bytes + UInt16(8).bytes + entry.offset.bytes : Data()
      var record = ZipFormat.centralSignature.bytes
      record += ZipFormat.version.bytes + ZipFormat.version.bytes
      record += common(entry, extraSize: UInt16(extra.count))
      // Comment length, disk number, attributes (2 + 4 bytes): none.
      record += Data(count: 10)
      record += (isFar ? UInt32.max : UInt32(entry.offset)).bytes
      record += entry.name + extra
      try write(record)
    }
    let size = offset - start
    let count = UInt64(entries.count)
    let isLarge = start >= limit || size >= limit || count >= min(limit, UInt64(UInt16.max))
    if isLarge { try writeLargeEnd(start: start, size: size, count: count) }
    let shortCount = isLarge ? UInt16.max : UInt16(count)
    var end = ZipFormat.endSignature.bytes + Data(count: 4)
    end += shortCount.bytes + shortCount.bytes
    end += (isLarge ? UInt32.max : UInt32(size)).bytes
    end += (isLarge ? UInt32.max : UInt32(start)).bytes + Data(count: 2)
    try write(end)
    try handle.close()
  }

  private func writeLargeEnd(start: UInt64, size: UInt64, count: UInt64) throws {
    let position = offset
    var end = ZipFormat.largeEndSignature.bytes + UInt64(44).bytes
    end += ZipFormat.largeVersion.bytes + ZipFormat.largeVersion.bytes + Data(count: 8)
    end += count.bytes + count.bytes + size.bytes + start.bytes
    // Where the record above is: disk 0, position, one disk in all.
    end += ZipFormat.locatorSignature.bytes + UInt32(0).bytes + position.bytes + UInt32(1).bytes
    try write(end)
  }

  /// The fields both headers share: flags (names are UTF-8), no compression, a fixed date,
  /// checksum, sizes, name length and length of the extra field.
  private func common(_ entry: Entry, extraSize: UInt16) -> Data {
    var data = ZipFormat.utf8Names.bytes + UInt16(0).bytes
    data += UInt16(0).bytes + ZipFormat.firstDate.bytes
    data += entry.checksum.bytes + entry.size.bytes + entry.size.bytes
    data += UInt16(entry.name.count).bytes + extraSize.bytes
    return data
  }

  private func write(_ data: Data) throws {
    try handle.write(contentsOf: data)
    offset += UInt64(data.count)
  }
}

/// Reads archives made by `ZipWriter`. The file comes from outside, so every position and
/// length in it is checked before it is used.
public final class ZipReader {
  private struct Entry {
    let checksum: UInt32
    let size: Int
    let offset: Int
  }

  /// Room for the names of several hundred thousand files.
  private static let listLimit = 64 << 20

  private let handle: FileHandle
  private let length: Int
  private var entries: [String: Entry] = [:]

  public var names: Set<String> { Set(entries.keys) }

  public init(url: URL) throws {
    handle = try FileHandle(forReadingFrom: url)
    length = Int(try handle.seekToEnd())
    try readList()
  }

  /// Nil when the archive has no such file. One with more than `limit` bytes is not read.
  public func data(_ name: String, limit: Int = .max) throws -> Data? {
    guard let entry = entries[name] else { return nil }
    guard entry.size <= limit else { throw ZipError.tooLarge }
    let header = try read(ZipFormat.localHeaderSize, at: entry.offset)
    guard header.uint32(at: 0) == ZipFormat.localSignature else { throw ZipError.damaged }
    let skipped = Int(header.uint16(at: 26)) + Int(header.uint16(at: 28))
    let data = try read(entry.size, at: entry.offset + ZipFormat.localHeaderSize + skipped)
    guard CRC32.checksum(of: data) == entry.checksum else { throw ZipError.damaged }
    return data
  }

  private func readList() throws {
    let tailSize = min(length, ZipFormat.endSize + Int(UInt16.max))
    let tail = try read(tailSize, at: length - tailSize)
    guard let end = Self.lastEnd(in: tail) else { throw ZipError.notAnArchive }
    var count = Int(tail.uint16(at: end + 10))
    var size = Int(tail.uint32(at: end + 12))
    var start = Int(tail.uint32(at: end + 16))
    if start == Int(UInt32.max) || count == Int(UInt16.max) {
      (count, size, start) = try readLargeEnd(before: length - tailSize + end)
    }
    guard size <= Self.listLimit else { throw ZipError.tooLarge }
    let list = try read(size, at: start)
    var position = 0
    var total = 0
    for _ in 0..<count {
      let (name, entry, next) = try Self.entry(in: list, at: position)
      let (sum, overflow) = total.addingReportingOverflow(entry.size)
      total = sum
      // Files that share bytes would unpack to more than the archive holds.
      guard !overflow, total <= length, entries.updateValue(entry, forKey: name) == nil else {
        throw ZipError.damaged
      }
      position = next
    }
  }

  private func readLargeEnd(before end: Int) throws -> (count: Int, size: Int, start: Int) {
    let locator = try read(ZipFormat.locatorSize, at: end - ZipFormat.locatorSize)
    guard locator.uint32(at: 0) == ZipFormat.locatorSignature,
      let position = Int(exactly: locator.uint64(at: 8))
    else { throw ZipError.damaged }
    let record = try read(ZipFormat.largeEndSize, at: position)
    guard record.uint32(at: 0) == ZipFormat.largeEndSignature,
      let count = Int(exactly: record.uint64(at: 32)), count >= 0,
      let size = Int(exactly: record.uint64(at: 40)),
      let start = Int(exactly: record.uint64(at: 48))
    else { throw ZipError.damaged }
    return (count, size, start)
  }

  private static func entry(
    in list: Data, at position: Int
  ) throws -> (name: String, entry: Entry, next: Int) {
    guard list.count - position >= ZipFormat.centralHeaderSize,
      list.uint32(at: position) == ZipFormat.centralSignature
    else { throw ZipError.damaged }
    let nameSize = Int(list.uint16(at: position + 28))
    let extraSize = Int(list.uint16(at: position + 30))
    let commentSize = Int(list.uint16(at: position + 32))
    let start = position + ZipFormat.centralHeaderSize
    let next = start + nameSize + extraSize + commentSize
    guard list.count >= next,
      let name = String(bytes: list.dropFirst(start).prefix(nameSize), encoding: .utf8)
    else { throw ZipError.damaged }
    let size = list.uint32(at: position + 24)
    guard list.uint16(at: position + 10) == 0, list.uint16(at: position + 8) & 1 == 0,
      list.uint32(at: position + 20) == size, size < .max
    else { throw ZipError.unsupported }
    var offset = Int(list.uint32(at: position + 42))
    if offset == Int(UInt32.max) {
      // The only field of its kind here, so it is the first one after the name.
      let extra = start + nameSize
      guard extraSize >= 12, list.uint16(at: extra) == ZipFormat.largeExtra,
        let far = Int(exactly: list.uint64(at: extra + 4))
      else { throw ZipError.unsupported }
      offset = far
    }
    let entry = Entry(checksum: list.uint32(at: position + 16), size: Int(size), offset: offset)
    return (name, entry, next)
  }

  /// Where the closing record starts. Searched from the end; a comment may follow it.
  private static func lastEnd(in tail: Data) -> Int? {
    guard tail.count >= ZipFormat.endSize else { return nil }
    return stride(from: tail.count - ZipFormat.endSize, through: 0, by: -1).first {
      tail.uint32(at: $0) == ZipFormat.endSignature
    }
  }

  private func read(_ count: Int, at offset: Int) throws -> Data {
    guard count >= 0, offset >= 0, count <= length, offset <= length - count else {
      throw ZipError.damaged
    }
    guard count > 0 else { return Data() }
    try handle.seek(toOffset: UInt64(offset))
    guard let data = try handle.read(upToCount: count), data.count == count else {
      throw ZipError.damaged
    }
    return data
  }
}

private enum ZipFormat {
  static let localSignature: UInt32 = 0x0403_4b50
  static let centralSignature: UInt32 = 0x0201_4b50
  static let endSignature: UInt32 = 0x0605_4b50
  static let largeEndSignature: UInt32 = 0x0606_4b50
  static let locatorSignature: UInt32 = 0x0706_4b50
  static let largeExtra: UInt16 = 1
  static let version: UInt16 = 20
  static let largeVersion: UInt16 = 45
  static let utf8Names: UInt16 = 1 << 11
  /// 1 January 1980, the first date ZIP knows. The real one is in the backup's own list.
  static let firstDate: UInt16 = 0x0021
  static let localHeaderSize = 30
  static let centralHeaderSize = 46
  static let endSize = 22
  static let largeEndSize = 56
  static let locatorSize = 20
}

enum CRC32 {
  private static let table: [UInt32] = (0..<256).map { index in
    (0..<8).reduce(UInt32(index)) { value, _ in
      value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
    }
  }

  static func checksum(of data: Data) -> UInt32 {
    var value = UInt32.max
    table.withUnsafeBufferPointer { table in
      data.withUnsafeBytes { bytes in
        for byte in bytes { value = table[Int((value ^ UInt32(byte)) & 0xFF)] ^ (value >> 8) }
      }
    }
    return ~value
  }
}

extension FixedWidthInteger {
  /// Lowest byte first, as ZIP stores numbers.
  fileprivate var bytes: Data { withUnsafeBytes(of: littleEndian) { Data($0) } }
}

extension Data {
  /// The caller made sure the bytes are there. Positions count from the start of the data.
  fileprivate func uint16(at offset: Int) -> UInt16 {
    UInt16(self[startIndex + offset]) | UInt16(self[startIndex + offset + 1]) << 8
  }

  fileprivate func uint32(at offset: Int) -> UInt32 {
    UInt32(uint16(at: offset)) | UInt32(uint16(at: offset + 2)) << 16
  }

  fileprivate func uint64(at offset: Int) -> UInt64 {
    UInt64(uint32(at: offset)) | UInt64(uint32(at: offset + 4)) << 32
  }
}
