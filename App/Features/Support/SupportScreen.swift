import DesignSystem
import SwiftUI

/// What happens to the user's notes, the privacy policy, and a way to write to us.
struct SupportScreen: View {
  @Environment(\.dismiss) private var dismiss
  let contacts: SupportContacts

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text(.Support.privacyMessage)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("support.privacyMessage")
          if let policy = contacts.privacyPolicy {
            Link(destination: policy) {
              row(.Support.privacyPolicy, systemImage: "hand.raised")
            }
            .accessibilityIdentifier("support.privacyPolicy")
          }
        }
        if let mail = contacts.mail, let url = mail.url {
          Section {
            Link(destination: url) {
              row(.Support.sendFeedback, systemImage: "envelope")
            }
            .accessibilityIdentifier("support.sendFeedback")
            // Shown and selectable: without a mail app the link opens nothing.
            Text(verbatim: mail.address)
              .textSelection(.enabled)
              .accessibilityIdentifier("support.address")
            Text(.Support.feedbackMessage)
              .font(.footnote)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        Section {
          Text(.Support.version(contacts.version))
            .textSelection(.enabled)
            .accessibilityIdentifier("support.version")
        }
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

  private func row(_ title: LocalizedStringResource, systemImage: String) -> some View {
    Label {
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: systemImage)
    }
    .frame(minHeight: Metrics.minTapTarget)
  }
}

extension View {
  func supportSheet(isPresented: Binding<Bool>) -> some View {
    sheet(isPresented: isPresented) { SupportScreen(contacts: SupportContacts()) }
  }
}

#Preview {
  SupportScreen(contacts: SupportContacts())
}
