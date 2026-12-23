import CoreGraphics

/// Spacing scale in points. Scale custom spacing with `@ScaledMetric` at the call site
/// so it follows Dynamic Type (docs/13 §3.1 rule 6).
public enum Spacing {
  public static let xxs: CGFloat = 4
  public static let xs: CGFloat = 8
  public static let s: CGFloat = 12
  public static let m: CGFloat = 16
  public static let l: CGFloat = 20
  public static let xl: CGFloat = 24
  public static let xxl: CGFloat = 32
}

/// Layout metrics shared across screens.
public enum Metrics {
  /// Maximum width for our own text layouts. External HTML ignores this.
  public static let readableWidth: CGFloat = 680
  /// Minimum touch target (Human Interface Guidelines).
  public static let minTapTarget: CGFloat = 44
  /// Avatar size in library rows, before Dynamic Type scaling.
  public static let rowAvatar: CGFloat = 40
}
