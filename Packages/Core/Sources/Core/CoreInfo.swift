/// Metadata about the Core module.
///
/// K1 placeholder so the package builds; real types arrive in K2
/// (`HTMLExtractor`, `DocumentInspector`, `SandboxPreparer`, `DependencyScanner`).
public enum CoreInfo {
  /// Bumped when the on-disk note format or the sandbox contract changes.
  public static let formatVersion = 1
}
