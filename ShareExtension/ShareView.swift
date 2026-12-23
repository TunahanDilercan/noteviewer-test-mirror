import Core
import Observation
import SwiftUI

/// State of one share session.
@Observable
@MainActor
final class ShareModel {
  enum State {
    case saving
    case saved
    case failed(ShareIntakeError)
  }

  private(set) var state: State = .saving
  private(set) var typeIdentifiers: [String] = []
  /// The note is being written for the app; closing now would cut that short.
  private(set) var isHandingOver = false
  private var isCancelled = false
  /// Kept so a temporary write failure can be retried without re-reading the item.
  private var payload: SharedPayload?

  func start(with items: [NSExtensionItem]) async {
    typeIdentifiers = items.flatMap { $0.attachments ?? [] }.flatMap(\.registeredTypeIdentifiers)
    do {
      let payload = try await ShareIntake.read(items)
      try await ShareIntake.validate(payload)
      self.payload = payload
      await deliver()
    } catch {
      state = .failed(error)
    }
  }

  /// Try Again after a temporary failure. A second tap finds the first one saving.
  func retry() async {
    guard canRetry else { return }
    await deliver()
  }

  /// Writes the validated item to the App Group inbox.
  private func deliver() async {
    guard let payload, !isCancelled else { return }
    state = .saving
    isHandingOver = true
    defer { isHandingOver = false }
    do {
      try await ShareIntake.deliver(payload)
      state = .saved
    } catch {
      state = .failed(error)
    }
  }

  /// The user closed the sheet before anything was written: nothing is saved later.
  func cancel() { isCancelled = true }

  var isSaving: Bool {
    if case .saving = state { return true }
    return false
  }

  var canRetry: Bool {
    if case .failed(let error) = state { return error.isRetryable && payload != nil }
    return false
  }
}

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
        Section {
          DisclosureGroup {
            ForEach(model.typeIdentifiers, id: \.self) { identifier in
              Text(verbatim: identifier)
                .font(.caption.monospaced())
                .textSelection(.enabled)
            }
            ExtensionLocalizationProbe()
          } label: {
            Text(.ShareExtension.detailsHeader)
          }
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
    case .saved:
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
          .foregroundStyle(.secondary)
      }
      .accessibilityElement(children: .combine)
    case .failed(let error):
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
  }

  private static func message(for error: ShareIntakeError) -> LocalizedStringResource {
    switch error {
    case .nothingSupported: .ShareExtension.nothingSupported
    case .tooLarge: .ShareExtension.tooLarge
    case .rejected(let reason): rejection(reason)
    case .inboxUnavailable: .ShareExtension.inboxUnavailable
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

/// K1 catalog experiment, kept in Details for device checks (ADR-0004): the extension's
/// own catalog resolves in several languages.
private struct ExtensionLocalizationProbe: View {
  private static let probeLocales = ["en", "de", "ja", "tr"]

  var body: some View {
    ForEach(Self.probeLocales, id: \.self) { identifier in
      LabeledContent {
        Text(verbatim: Self.localizedDone(in: identifier))
      } label: {
        Text(verbatim: identifier)
          .monospaced()
      }
    }
  }

  private static func localizedDone(in identifier: String) -> String {
    var resource = LocalizedStringResource.ShareExtension.done
    resource.locale = Locale(identifier: identifier)
    return String(localized: resource)
  }
}
