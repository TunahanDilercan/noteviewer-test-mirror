import Core

/// K1 placeholder so the package builds; real types arrive in K5
/// (`FileStore`, `ImportService`, `InboxService`, `Reconciler`, SwiftData schema).
public enum PersistenceInfo {
  /// Schema version of the SwiftData store (first `VersionedSchema` is v1).
  public static let schemaVersion = 1

  /// The note format this store writes, taken from Core.
  public static let noteFormatVersion = CoreInfo.formatVersion
}
