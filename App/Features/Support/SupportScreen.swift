import DesignSystem
import SwiftUI

/// What happens to the user's notes, the privacy policy, and a way to write to us.
struct SupportScreen: View {
  @Environment(\.dismiss) private var dismiss
  let contacts: SupportContacts
  /// What the app counted on this device (`UsageCounts.report`), empty at first.
  var usageReport = ""
  /// Never remembered: each email is a new decision.
  @State private var includesCounts = false

  var body: some View {
    NavigationStack {
      // A plain scroll view, not a Form: in a Form the accessibility audit finds text that
      // does not grow or is cut off at large sizes.
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.xl) {
          privacy
          feedback
          licenses
          Text(.Support.version(contacts.version))
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("support.version")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.l)
        .readableContentWidth()
      }
      .navigationTitle(Text(.Support.title))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .cancel) {
            dismiss()
          } label: {
            Label {
              Text(.Store.close)
            } icon: {
              Image(systemName: "xmark")
            }
            .labelStyle(.iconOnly)
          }
          .accessibilityIdentifier("support.close")
        }
      }
    }
  }

  private var privacy: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      Text(.Support.privacyMessage)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("support.privacyMessage")
      if let policy = contacts.privacyPolicy {
        Link(destination: policy) {
          actionLabel(.Support.privacyPolicy, symbol: "hand.raised")
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("support.privacyPolicy")
      }
    }
  }

  @ViewBuilder
  private var feedback: some View {
    if let mail = contacts.mail, let url = mail.url(adding: includesCounts ? usageReport : "") {
      VStack(alignment: .leading, spacing: Spacing.m) {
        Link(destination: url) {
          actionLabel(.Support.sendFeedback, symbol: "envelope")
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("support.sendFeedback")
        // Shown and selectable: without a mail app the link opens nothing.
        Text(verbatim: mail.address)
          .fixedSize(horizontal: false, vertical: true)
          .textSelection(.enabled)
          .accessibilityIdentifier("support.address")
        Text(.Support.feedbackMessage)
          .font(.footnote)
          .fixedSize(horizontal: false, vertical: true)
        if !usageReport.isEmpty { usageCounts }
      }
    }
  }

  /// What would be added is on screen, word for word, before the email is even opened.
  private var usageCounts: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Toggle(isOn: $includesCounts) {
        Text(.Support.includeCounts)
          .fixedSize(horizontal: false, vertical: true)
      }
      .accessibilityIdentifier("support.includeCounts")
      Text(.Support.includeCountsMessage)
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
      if includesCounts {
        VStack(alignment: .leading, spacing: Spacing.xs) {
          ForEach(usageReport.split(separator: "\n"), id: \.self) { line in
            Text(verbatim: String(line))
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .font(.footnote)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("support.counts")
      }
    }
  }

  private var licenses: some View {
    NavigationLink {
      LicensesScreen()
    } label: {
      actionLabel(.Support.licenses, symbol: "doc.text")
    }
    .buttonStyle(.bordered)
    .accessibilityIdentifier("support.licenses")
  }

  private func actionLabel(_ title: LocalizedStringResource, symbol: String) -> some View {
    Label {
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: symbol)
    }
    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
  }
}

extension View {
  func supportSheet(isPresented: Binding<Bool>, usage: UsageLog) -> some View {
    sheet(isPresented: isPresented) {
      SupportScreen(contacts: SupportContacts(), usageReport: usage.counts.report)
    }
  }
}

#Preview {
  SupportScreen(contacts: SupportContacts())
}
