import Core
import DesignSystem
import SwiftUI

/// Sheet for pasting HTML from an AI chat. Shows live whether a full page was found.
struct PasteImportSheet: View {
  @Environment(\.dismiss) private var dismiss
  @ScaledMetric(relativeTo: .body) private var editorMinHeight: CGFloat = 220
  @State private var text = ""
  @State private var isImporting = false

  /// Returns whether the paste became a note; the sheet closes only then.
  let onOpen: (String) async -> Bool

  private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextEditor(text: $text)
            .font(.body.monospaced())
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .frame(minHeight: editorMinHeight)
            .overlay(alignment: .topLeading) {
              if text.isEmpty {
                Text(.Import.pastePlaceholder)
                  .foregroundStyle(.tertiary)
                  .padding(.top, Spacing.xs)
                  .padding(.leading, Spacing.xxs)
                  .allowsHitTesting(false)
                  .accessibilityHidden(true)
              }
            }
            .accessibilityLabel(Text(.Import.pasteTitle))
            .accessibilityIdentifier("paste.editor")
          PasteButton(payloadType: String.self) { strings in
            Task { @MainActor in text = strings.joined(separator: "\n") }
          }
        } footer: {
          Text(.Import.pasteHint)
        }

        if !trimmed.isEmpty {
          Section {
            DetectionStatus(isPage: HTMLDocumentExtractor.containsDocument(text))
          }
        }
      }
      .navigationTitle(Text(.Import.pasteTitle))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            Text(.Import.cancelAction)
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            Task { await open() }
          } label: {
            Text(.Import.openAction)
          }
          .disabled(trimmed.isEmpty || isImporting)
          .accessibilityIdentifier("paste.open")
        }
      }
    }
  }

  private func open() async {
    isImporting = true
    defer { isImporting = false }
    if await onOpen(text) { dismiss() }
  }
}

private struct DetectionStatus: View {
  let isPage: Bool

  var body: some View {
    if isPage {
      Label {
        Text(.Import.foundPage)
      } icon: {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
      }
    } else {
      Label {
        Text(.Import.noPageYet)
      } icon: {
        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
      }
      .foregroundStyle(.secondary)
    }
  }
}

#Preview {
  PasteImportSheet { _ in true }
}
