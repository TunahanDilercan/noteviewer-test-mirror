import DesignSystem
import Persistence
import SwiftUI

/// Picks the folder for one note: none, an existing folder, or a new one.
struct FolderPickerSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var newName = ""
  @State private var isMoving = false
  @State private var showsPro = false
  @State private var error: PresentedError?

  let current: String?
  let folders: [String]
  let pro: ProStore
  let onSelect: @MainActor (String?) async throws -> Void

  private var trimmedName: String {
    newName.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          choice(nil) {
            Label {
              Text(.Library.noFolder)
            } icon: {
              Image(systemName: "tray")
            }
          }
        }
        if !folders.isEmpty {
          Section {
            ForEach(folders, id: \.self) { name in
              choice(name) {
                Label {
                  Text(verbatim: name)
                } icon: {
                  Image(systemName: "folder")
                }
              }
            }
          } header: {
            Text(.Library.folders)
          }
        }
        Section {
          TextField(text: $newName, prompt: Text(.Library.folderNamePlaceholder)) {
            Text(.Library.newFolder)
          }
          .submitLabel(.done)
          .onSubmit(createFolder)
          .accessibilityIdentifier("folder.name")
          Button(action: createFolder) {
            Text(.Library.createFolder)
          }
          .disabled(trimmedName.isEmpty)
          .accessibilityIdentifier("folder.create")
        } header: {
          Text(.Library.newFolder)
        }
      }
      .disabled(isMoving)
      .navigationTitle(Text(.Library.moveToFolder))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            Text(.Import.cancelAction)
          }
        }
      }
    }
    .sheet(isPresented: $showsPro) { ProScreen(store: pro, wanted: .folders) }
    .userFacingErrorAlert($error)
  }

  private func choice(_ folder: String?, @ViewBuilder label: () -> some View) -> some View {
    Button {
      select(folder)
    } label: {
      HStack {
        label()
        Spacer()
        if current == folder {
          Image(systemName: "checkmark")
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
        }
      }
      .contentShape(.rect)
    }
    .foregroundStyle(.primary)
    .accessibilityAddTraits(current == folder ? .isSelected : [])
  }

  private func createFolder() {
    guard !trimmedName.isEmpty else { return }
    select(trimmedName)
  }

  private func select(_ folder: String?) {
    guard !isMoving else { return }
    isMoving = true
    Task {
      defer { isMoving = false }
      do {
        try await onSelect(folder)
        dismiss()
      } catch FolderLimitError.reached {
        showsPro = true
      } catch {
        self.error = PresentedError(error: .storageFailure)
      }
    }
  }
}

#Preview {
  FolderPickerSheet(
    current: "Biology", folders: ["Biology", "History"], pro: ProStore(isEnabled: false)
  ) { _ in }
}
