import SwiftUI

/// A card that explains a problem and offers what to do next (docs/13 §7: every error has
/// a recovery action). Callers pass already-localized `Text`.
public struct InlineMessage<Actions: View>: View {
  private let systemImage: String
  private let title: Text
  private let message: Text
  private let actions: Actions

  public init(
    systemImage: String,
    title: Text,
    message: Text,
    @ViewBuilder actions: () -> Actions
  ) {
    self.systemImage = systemImage
    self.title = title
    self.message = message
    self.actions = actions()
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Label {
        title.font(.headline)
      } icon: {
        Image(systemName: systemImage)
          .foregroundStyle(.tint)
          .accessibilityHidden(true)
      }
      // Not secondary: it says what went wrong, and gray text this small is too faint.
      message
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
      AdaptiveStack {
        actions
      }
    }
    .padding(Spacing.m)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.background.secondary, in: .rect(cornerRadius: Radius.card))
    .accessibilityElement(children: .contain)
  }
}

extension InlineMessage where Actions == EmptyView {
  public init(systemImage: String, title: Text, message: Text) {
    self.init(systemImage: systemImage, title: title, message: message) { EmptyView() }
  }
}
