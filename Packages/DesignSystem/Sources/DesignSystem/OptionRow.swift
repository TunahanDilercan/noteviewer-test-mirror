import SwiftUI

/// A large, tappable answer or destination: symbol, title and one line that says what
/// happens next. The whole card is the button.
public struct OptionRow: View {
  private let systemImage: String
  private let title: Text
  private let detail: Text
  private let action: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .title2) private var symbolWidth: CGFloat = 32

  public init(systemImage: String, title: Text, detail: Text, action: @escaping () -> Void) {
    self.systemImage = systemImage
    self.title = title
    self.detail = detail
    self.action = action
  }

  public var body: some View {
    Button(action: action) {
      HStack(spacing: Spacing.m) {
        // At accessibility sizes the text needs the whole width.
        if !dynamicTypeSize.isAccessibilitySize {
          Image(systemName: systemImage)
            .font(.title2)
            .foregroundStyle(.tint)
            .frame(width: symbolWidth)
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          title
            .font(.headline)
            .foregroundStyle(Color.primary)
          detail
            .font(.subheadline)
            .foregroundStyle(Color.secondary)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.forward")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
      .padding(Spacing.m)
      .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
      .background(.background.secondary, in: .rect(cornerRadius: Radius.card))
      .contentShape(.rect(cornerRadius: Radius.card))
    }
    .buttonStyle(.plain)
  }
}
