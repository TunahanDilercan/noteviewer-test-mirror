import Core
import DesignSystem
import Persistence
import SwiftUI
import UniformTypeIdentifiers

/// Root of every window: the note library and the selected note, side by side on
/// regular widths and stacked on compact widths (docs/13 §3.1 rule 3).
struct LibraryScreen: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var router: AppRouter
  @State private var model: LibraryModel
  @State private var isLinkHelpPresented = false
  private let dependencies: AppDependencies
  /// Files opened in the app ("Open in…"), queued until a library is open. Nil in previews.
  private let opener: LibraryOpener<AppDependencies>?

  init(dependencies: AppDependencies, opener: LibraryOpener<AppDependencies>? = nil) {
    self.dependencies = dependencies
    self.opener = opener
    let router = AppRouter()
    _router = State(initialValue: router)
    _model = State(initialValue: LibraryModel(dependencies: dependencies, router: router))
  }

  var body: some View {
    NavigationSplitView {
      sidebar
    } detail: {
      if let note = model.note(id: router.selectedNoteID) {
        // One reader per note: switching notes side by side on iPad saves the old
        // note's place (onDisappear) and starts the new one with its own zoom and place.
        ReaderScreen(note: note, dependencies: dependencies)
          .id(note.id)
      } else {
        CenteredScrollView {
          ContentUnavailableView {
            Label {
              Text(.Library.selectNoteTitle)
            } icon: {
              Image(systemName: "sidebar.left")
                .accessibilityHidden(true)
            }
          } description: {
            Text(.Library.selectNoteMessage)
          }
        }
      }
    }
    .fileImporter(
      isPresented: $router.isFileImporterPresented,
      allowedContentTypes: [.html, .plainText]
    ) { result in
      if case .success(let url) = result {
        Task { await model.importFile(at: url, source: .filePicker) }
      }
    }
    .sheet(item: $router.movingNote) { note in
      FolderPickerSheet(
        current: note.folder, folders: model.folders, pro: dependencies.pro
      ) { folder in
        try await model.move(note, to: folder)
      }
    }
    .sheet(isPresented: $router.isPasteSheetPresented) {
      PasteImportSheet { text in await model.importPasted(text) }
    }
    .sheet(
      isPresented: $router.isAIPromptSheetPresented,
      onDismiss: { router.aiPromptSheetDismissed() }
    ) {
      AIPromptSheet { router.opensPasteAfterAIPrompt = true }
    }
    .sheet(isPresented: $router.isProSheetPresented) {
      ProScreen(store: dependencies.pro)
    }
    .userFacingErrorAlert($router.presentedError)
    .deleteNoteAlert($router.deletingNote) { note in
      Task { await model.delete(note.id) }
    }
    .onChange(of: dependencies.deletedNotes.latest) { _, deletion in
      guard let deletion else { return }
      Task { await model.noteWasDeleted(deletion.noteID) }
    }
    .onChange(of: opener?.pendingFiles.count ?? 0) { importOpenedFiles() }
    .task {
      await dependencies.pro.refresh()
    }
    .task {
      await model.start()
      importOpenedFiles()
      if let html = UITestSupport.importHTML {
        _ = await model.importPasted(html)
        if UITestSupport.breaksRender, let id = router.selectedNoteID {
          try? FileManager.default.removeItem(at: dependencies.files.renderURL(for: id))
        }
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        importOpenedFiles()
        Task { await model.refresh() }
        Task { await dependencies.pro.refresh() }
      }
    }
  }

  /// Imports opened files one at a time, in order (`LibraryOpener.importPendingFiles`).
  /// Runs when a file arrives, when the library starts and when the app becomes active,
  /// which is when a file that could not be saved is tried again.
  private func importOpenedFiles() {
    guard let opener, !opener.pendingFiles.isEmpty else { return }
    Task {
      await opener.importPendingFiles { url in
        await model.importFile(at: url, source: .openIn)
      }
    }
  }

  private var sidebar: some View {
    Group {
      if model.hasLoaded && model.notes.isEmpty {
        // Scrollable, so large text sizes and long translations never get clipped.
        CenteredScrollView {
          EmptyLibraryView(
            router: router, model: model, isLinkHelpPresented: $isLinkHelpPresented)
        }
      } else {
        noteList
      }
    }
    .safeAreaInset(edge: .bottom) {
      if model.hasWaitingShares {
        WaitingSharesNotice(isRetrying: model.isRetryingShares) {
          Task { await model.retryWaitingShares() }
        }
      }
    }
    .navigationTitle(Text(.Library.title))
    // On its own line: beside the buttons of the iPad sidebar it was cut to one letter.
    .navigationBarTitleDisplayMode(.large)
    .alert(Text(.Library.linkHelp), isPresented: $isLinkHelpPresented) {
      Button {
        router.isFileImporterPresented = true
      } label: {
        Text(.Library.openFile)
      }
      Button {
        router.isPasteSheetPresented = true
      } label: {
        Text(.Library.pasteHTML)
      }
      Button(role: .cancel) {
      } label: {
        Text(.Import.cancelAction)
      }
    } message: {
      Text(.Library.linkHelpMessage)
    }
    .toolbar {
      // With notes in the library the empty-state button is gone; Open Note stays one
      // tap away next to the Add menu.
      if !model.notes.isEmpty {
        ToolbarItem(placement: .primaryAction) {
          Button {
            router.isFileImporterPresented = true
          } label: {
            Label {
              Text(.Library.openFile)
            } icon: {
              Image(systemName: "folder")
            }
          }
          .accessibilityIdentifier("library.toolbarOpenNote")
        }
      }
      ToolbarItem(placement: .primaryAction) { addMenu }
      if dependencies.pro.isEnabled {
        ToolbarItem(placement: .secondaryAction) {
          Button {
            router.isProSheetPresented = true
          } label: {
            Label {
              Text(.Store.proTitle)
            } icon: {
              Image(systemName: "star")
            }
          }
          .accessibilityIdentifier("library.pro")
        }
      }
      if !model.notes.isEmpty {
        ToolbarItem(placement: .topBarLeading) { filterMenu }
      }
    }
  }

  private var filterMenu: some View {
    Menu {
      Picker(selection: $model.filter) {
        Label {
          Text(.Library.allNotes)
        } icon: {
          Image(systemName: "tray.full")
        }
        .tag(LibraryFilter.all)
        Label {
          Text(.Library.favoritesFilter)
        } icon: {
          Image(systemName: "star")
        }
        .tag(LibraryFilter.favorites)
        if !model.folders.isEmpty {
          Section {
            ForEach(model.folders, id: \.self) { name in
              Label {
                Text(verbatim: name)
              } icon: {
                Image(systemName: "folder")
              }
              .tag(LibraryFilter.folder(name))
            }
          } header: {
            Text(.Library.folders)
          }
        }
      } label: {
        Text(.Library.filterMenu)
      }
      .pickerStyle(.inline)
    } label: {
      Label {
        Text(.Library.filterMenu)
      } icon: {
        Image(
          systemName: model.filter == .all
            ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
      }
    }
    .accessibilityIdentifier("library.filter")
  }

  private var noteList: some View {
    List(selection: $router.selectedNoteID) {
      ForEach(model.visibleNotes) { note in
        NoteRow(note: note, hasHandwriting: model.hasHandwriting(note))
          .tag(note.id)
          // Not the destructive role: the row would slide away before the answer.
          .swipeActions(edge: .trailing) { deleteButton(note, role: nil).tint(.red) }
          .swipeActions(edge: .leading) { favoriteButton(note) }
          .contextMenu {
            favoriteButton(note)
            moveButton(note)
            deleteButton(note, role: .destructive)
          }
      }
    }
    .overlay {
      if model.isSearchingWithoutResults {
        ContentUnavailableView.search(text: model.searchText)
      } else if model.isFilteredEmpty {
        ContentUnavailableView {
          Label {
            Text(.Library.noResultsTitle)
          } icon: {
            Image(systemName: "line.3.horizontal.decrease.circle")
              .accessibilityHidden(true)
          }
        }
      }
    }
    .searchable(text: $model.searchText, prompt: Text(.Library.searchPrompt))
    .refreshable { await model.refresh() }
  }

  private var addMenu: some View {
    Menu {
      Button {
        router.isFileImporterPresented = true
      } label: {
        Label {
          Text(.Library.openFile)
        } icon: {
          Image(systemName: "folder")
        }
      }
      .keyboardShortcut("o", modifiers: .command)
      Button {
        router.isPasteSheetPresented = true
      } label: {
        Label {
          Text(.Library.pasteHTML)
        } icon: {
          Image(systemName: "doc.on.clipboard")
        }
      }
      .keyboardShortcut("v", modifiers: [.command, .shift])
      Button {
        router.isAIPromptSheetPresented = true
      } label: {
        Label {
          Text(.Import.aiPromptTitle)
        } icon: {
          Image(systemName: "text.bubble")
        }
      }
      .accessibilityIdentifier("library.menuAIPrompt")
      Button {
        isLinkHelpPresented = true
      } label: {
        Label {
          Text(.Library.linkHelp)
        } icon: {
          Image(systemName: "link")
        }
      }
      .accessibilityIdentifier("library.menuLinkHelp")
      Divider()
      Button {
        Task { await model.importSample() }
      } label: {
        Label {
          Text(.Library.trySample)
        } icon: {
          Image(systemName: "sparkles")
        }
      }
      .accessibilityIdentifier("library.menuSample")
    } label: {
      Label {
        Text(.Library.addMenu)
      } icon: {
        Image(systemName: "plus")
      }
    }
    .accessibilityIdentifier("library.add")
  }

  private func deleteButton(_ note: NoteSummary, role: ButtonRole?) -> some View {
    Button(role: role) {
      router.deletingNote = note
    } label: {
      Label {
        Text(.Library.delete)
      } icon: {
        Image(systemName: "trash")
      }
    }
  }

  private func moveButton(_ note: NoteSummary) -> some View {
    Button {
      router.movingNote = note
    } label: {
      Label {
        Text(.Library.moveToFolder)
      } icon: {
        Image(systemName: "folder")
      }
    }
  }

  private func favoriteButton(_ note: NoteSummary) -> some View {
    Button {
      Task { await model.toggleFavorite(note) }
    } label: {
      Label {
        note.isFavorite ? Text(.Library.unfavorite) : Text(.Library.favorite)
      } icon: {
        Image(systemName: note.isFavorite ? "star.slash" : "star")
      }
    }
    .tint(.yellow)
  }
}

#Preview("Empty") {
  LibraryScreen(dependencies: .inMemory())
}

#Preview("Notes") {
  LibraryScreen(
    dependencies: .inMemory([
      NoteSummary(title: "Mitoz ve Mayoz", source: .openIn, byteSize: 1, isFavorite: true),
      NoteSummary(title: "Derivative rules", source: .paste, byteSize: 1, requiresNetwork: true),
    ]))
}
