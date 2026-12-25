import Core
import SwiftUI

/// Share sheet UI: saves the item for the app (the extension cannot open the app,
/// docs/04), then says where to find it.
struct ShareView: View {
  let model: ShareModel
  let onDone: @MainActor () -> Void

  var body: some View {
    NavigationStack {
      List {
        Section {
          status
        }
      }
      .navigationTitle(Text(.ShareExtension.title))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        // An app that never delivers its file must not trap the user here.
        if model.isSaving {
          ToolbarItem(placement: .cancellationAction) {
            Button {
              model.cancel()
              onDone()
            } label: {
              Text(.ShareExtension.cancel)
            }
            .disabled(model.isHandingOver)
          }
        } else {
          ToolbarItem(placement: .confirmationAction) {
            Button {
              onDone()
            } label: {
              Text(.ShareExtension.done)
            }
          }
        }
      }
    }
  }

  @ViewBuilder
  private var status: some View {
    switch model.state {
    case .saving:
      Label {
        Text(.ShareExtension.saving)
      } icon: {
        ProgressView()
      }
    case .saved(let problem):
      VStack(alignment: .leading, spacing: 6) {
        Label {
          Text(.ShareExtension.savedTitle)
            .font(.headline)
        } icon: {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.green)
        }
        Text(.ShareExtension.savedMessage)
          .font(.subheadline)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("share.saved")
      // One of several files did not make it: said beside the good news.
      if let problem { failure(problem) }
    case .failed(let error):
      failure(error)
    }
  }

  private func failure(_ error: ShareIntakeError) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Label {
        Text(Self.message(for: error))
          .fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "exclamationmark.triangle.fill")
          .foregroundStyle(.orange)
      }
      .accessibilityIdentifier("share.error")
      if model.canRetry {
        Button {
          Task { await model.retry() }
        } label: {
          Text(.ShareExtension.tryAgain)
        }
        .accessibilityIdentifier("share.retry")
      }
    }
  }

  private static func message(for error: ShareIntakeError) -> LocalizedStringResource {
    switch error {
    case .nothingSupported: .ShareExtension.nothingSupported
    case .tooLarge: .ShareExtension.tooLarge
    case .rejected(let reason): rejection(reason)
    case .inboxUnavailable: .ShareExtension.inboxUnavailable
    case .readFailed: .ShareExtension.readFailed
    case .writeFailed: .ShareExtension.writeFailed
    }
  }

  private static func rejection(_ reason: CoreError) -> LocalizedStringResource {
    switch reason {
    case .emptyInput: .ShareExtension.rejectedEmpty
    case .undecodable: .ShareExtension.rejectedUnreadable
    case .tooLarge: .ShareExtension.tooLarge
    case .notHTMLDocument(let kind):
      switch kind {
      case .jsxSource: .ShareExtension.rejectedJSX
      case .htmlFragment: .ShareExtension.rejectedFragment
      case .markdown: .ShareExtension.rejectedMarkdown
      case .plainText, .empty, .htmlDocument: .ShareExtension.rejectedPlainText
      }
    }
  }
}
