import SwiftUI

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
  /// Widest a pair of stacked main buttons gets on a large window.
  public static let actionWidth: CGFloat = 340
  /// Avatar size in library rows, before Dynamic Type scaling.
  public static let rowAvatar: CGFloat = 40
}

/// Corner radii of our own cards and boxes. Buttons and bars use the system's shapes.
public enum Radius {
  /// A small box inside other content, such as the prompt text or a hint.
  public static let box: CGFloat = 12
  /// A card or a row that stands on its own.
  public static let card: CGFloat = 16
}

/// The only motion of our own; everything else is the system's (docs/21).
public enum Motion {
  /// Something appears or leaves in place. A fade moves nothing, so it also stays when
  /// Reduce Motion is on.
  public static let fade = Animation.easeInOut(duration: 0.2)
}
