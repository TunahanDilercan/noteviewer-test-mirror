import Foundation

/// A finished hand-off from the share extension, waiting in the App Group inbox.
public struct Delivery: Identifiable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable {
    case file
    case text
  }

  public struct Info: Codable, Equatable, Sendable {
    public var kind: Kind
    public var filename: String?
    public var createdAt: Date
  }

  public let id: UUID
  public let info: Info
  let payloadURL: URL

  public func payload() throws -> Data {
    try Data(contentsOf: payloadURL)
  }
}

/// One look at the inbox (`InboxService.scan()`).
public struct InboxScan: Sendable, Equatable {
  /// Ready deliveries, oldest first.
  public var deliveries: [Delivery] = []
  /// `.ready` deliveries whose `info.json` is missing or damaged; kept in the inbox.
  public var unreadable = 0

  public init() {}
}

/// The App Group inbox between the share extension and the app (docs/13 §6):
///
///     Inbox/<id>.partial/   being written by the extension (ignored by the app)
///     Inbox/<id>.ready/     complete: payload + info.json
///
/// The extension renames `.partial` to `.ready` in one step, so the app never sees a
/// half-written delivery. The app imports a ready delivery with its id as `deliveryID`
/// (idempotent) and then removes it.
public struct InboxService: Sendable {
  static let partialSuffix = ".partial"
  static let readySuffix = ".ready"
  static let payloadName = "payload"
  static let infoName = "info.json"

  public let root: URL

  public init(root: URL) {
    self.root = root
  }

  /// The inbox inside the shared App Group container, or `nil` when the entitlement is
  /// missing (e.g. unsigned simulator builds).
  public static func appGroup(_ identifier: String) -> InboxService? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
      .map { InboxService(root: $0.appending(path: "Inbox", directoryHint: .isDirectory)) }
  }

  // MARK: - Extension side

  /// Writes a delivery and publishes it atomically. Returns its id.
  @discardableResult
  public func deliver(
    _ payload: Data, kind: Delivery.Kind, filename: String?, now: Date = .now
  )
    throws -> UUID
  {
    let fileManager = FileManager.default
    let id = UUID()
    let partial = root.appending(
      path: id.uuidString + Self.partialSuffix, directoryHint: .isDirectory)
    try fileManager.createDirectory(at: partial, withIntermediateDirectories: true)
    try payload.write(to: partial.appending(path: Self.payloadName), options: .atomic)
    let info = Delivery.Info(kind: kind, filename: filename, createdAt: now)
    try Self.encoder.encode(info).write(
      to: partial.appending(path: Self.infoName), options: .atomic)
    try fileManager.moveItem(at: partial, to: readyURL(for: id))
    return id
  }

  // MARK: - App side

  /// Ready deliveries, oldest first.
  public func readyDeliveries() throws -> [Delivery] {
    try scan().deliveries
  }

  /// What the inbox holds. A missing inbox folder (nothing shared yet) is empty, and
  /// `.partial` deliveries (still being written) are not counted. A `.ready` delivery
  /// whose `info.json` is missing or damaged is counted in `unreadable` and kept; a
  /// folder that cannot be listed throws.
  public func scan() throws -> InboxScan {
    let names: [String]
    do {
      names = try FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false))
    } catch {
      if NoteFileStore.isNoSuchFile(error) { return InboxScan() }
      throw error
    }
    var scan = InboxScan()
    for name in names where name.hasSuffix(Self.readySuffix) {
      guard let id = UUID(uuidString: String(name.dropLast(Self.readySuffix.count))) else {
        continue
      }
      let folder = readyURL(for: id)
      guard
        let data = try? Data(contentsOf: folder.appending(path: Self.infoName)),
        let info = try? Self.decoder.decode(Delivery.Info.self, from: data)
      else {
        scan.unreadable += 1
        continue
      }
      scan.deliveries.append(
        Delivery(id: id, info: info, payloadURL: folder.appending(path: Self.payloadName)))
    }
    scan.deliveries.sort { $0.info.createdAt < $1.info.createdAt }
    return scan
  }

  /// Removes a delivery after it was imported (or rejected).
  public func remove(_ id: UUID) throws {
    let folder = readyURL(for: id)
    if FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  /// Removes `.partial` folders older than `age` (an extension killed mid-write).
  public func removeStalePartials(olderThan age: TimeInterval, now: Date = .now) throws {
    guard FileManager.default.fileExists(atPath: root.path(percentEncoded: false)) else { return }
    let fileManager = FileManager.default
    for name in try fileManager.contentsOfDirectory(atPath: root.path(percentEncoded: false))
    where name.hasSuffix(Self.partialSuffix) {
      let url = root.appending(path: name, directoryHint: .isDirectory)
      let created =
        (try? fileManager.attributesOfItem(atPath: url.path(percentEncoded: false))[.creationDate])
        as? Date
      if let created, now.timeIntervalSince(created) > age {
        try fileManager.removeItem(at: url)
      }
    }
  }

  // MARK: - Private

  private func readyURL(for id: UUID) -> URL {
    root.appending(path: id.uuidString + Self.readySuffix, directoryHint: .isDirectory)
  }

  private static var encoder: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return encoder
  }

  private static var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}
