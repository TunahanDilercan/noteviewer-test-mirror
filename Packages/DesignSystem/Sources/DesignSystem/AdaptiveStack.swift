import SwiftUI

/// Lays out its children side by side when they fit, otherwise one under another.
///
/// Use it for groups of buttons or labels whose width depends on the translation and the
/// user's text size (docs/13 §3.1 rule 2, 4). At accessibility text sizes it always
/// stacks vertically, even if a narrow layout would technically fit.
public struct AdaptiveStack<Content: View>: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private let spacing: CGFloat
  private let content: Content

  public init(spacing: CGFloat = Spacing.s, @ViewBuilder content: () -> Content) {
    self.spacing = spacing
    self.content = content()
  }

  public var body: some View {
    if dynamicTypeSize.isAccessibilitySize {
      vertical
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: spacing) { content }
        vertical
      }
    }
  }

  private var vertical: some View {
    VStack(alignment: .leading, spacing: spacing) { content }
  }
}
