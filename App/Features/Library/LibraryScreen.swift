import Core
import DesignSystem
import Persistence
import SwiftUI
import UniformTypeIdentifiers

/// Root of every window: the note library and the selected note, side by side on
/// regular widths and stacked on compact widths (docs/13 §3.1 rule 3).
struct LibraryScreen: View {
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.horizontalSizeClass) private var sizeClass
  @AppStorage(WelcomeSheet.wasAskedKey) private var wasWelcomeAsked = false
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
        ReaderScreen(note: note, dependencies: dependencies, actions: actions(for: note))
          .id(note.id)
      } else {
        CenteredScrollView {
          if model.hasLoaded {
            LibraryStartView(
              router: router, model: model, isLinkHelpPresented: $isLinkHelpPresented)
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
    .sheet(isPresented: $router.isWelcomePresented, onDismiss: welcomeEnded) {
      WelcomeSheet { router.firstNotePlace = $0 }
    }
    .userFacingErrorAlert($router.presentedError)
    .reminderPermissionAlert(dependencies.reminders)
    .deleteNoteAlert($router.deletingNote) { note in
      Task { await model.delete(note.id) }
    }
    .onChange(of: dependencies.deletedNotes.latest) { _, deletion in
      guard let deletion else { return }
      Task { await model.noteWasDeleted(deletion.noteID) }
    }
    .onChange(of: opener?.pendingFiles.count ?? 0) { importOpenedFiles() }
    // A reminder was tapped, also the one that launched the app.
    .onChange(of: ReminderTaps.shared.openedNote, initial: true) { openRemindedNote() }
    .onChange(of: model.hasLoaded) { openRemindedNote() }
    // A note arrived from another app meanwhile: it comes first, not the questions.
    .onChange(of: model.notes.isEmpty) { _, isEmpty in
      if !isEmpty { router.isWelcomePresented = false }
    }
    // Back in the library: the note just read is the newest one now.
    .onChange(of: router.selectedNoteID) { _, selected in
      if selected == nil { Task { await model.reload() } }
    }
    .task {
      await dependencies.pro.refresh()
    }
    .task {
      await model.start()
      importOpenedFiles()
      askWelcomeQuestions()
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

  private func openRemindedNote() {
    guard model.hasLoaded, let id = ReminderTaps.shared.openedNote else { return }
    ReminderTaps.shared.openedNote = nil
    if model.note(id: id) != nil { router.selectedNoteID = id }
  }

  private func askWelcomeQuestions() {
    guard UITestSupport.allowsWelcome,
      WelcomeRule.shouldAsk(
        wasAskedBefore: wasWelcomeAsked, noteCount: model.notes.count,
        isOpeningFile: !(opener?.pendingFiles.isEmpty ?? true),
        hasWaitingShares: model.hasWaitingShares)
    else { return }
    router.isWelcomePresented = true
  }

  /// Answered, skipped or swiped away: never asked again. Then what the user chose opens.
  private func welcomeEnded() {
    wasWelcomeAsked = true
    switch router.takeFirstNotePlace() {
    case .files: router.isFileImporterPresented = true
    case .aiChat: router.isAIPromptSheetPresented = true
    case .nowhereYet: Task { await model.importSample() }
    case nil: break
    }
  }

  private func actions(for note: NoteSummary) -> ReaderNoteActions {
    ReaderNoteActions(
      toggleFavorite: { Task { await model.toggleFavorite(note) } },
      move: { router.movingNote = note },
      delete: { router.deletingNote = note })
  }

  private var sidebar: some View {
    Group {
      if model.hasLoaded && model.notes.isEmpty {
        // Scrollable, so large text sizes and long translations never get clipped.
        CenteredScrollView {
          if sizeClass == .regular {
            // The ways to add a note are beside it (`LibraryStartView`).
            Text(.Library.emptyTitle)
              .foregroundStyle(.secondary)
              .padding()
              .accessibilityIdentifier("library.emptySidebar")
          } else {
            EmptyLibraryView(
              router: router, model: model, isLinkHelpPresented: $isLinkHelpPresented)
          }
        }
      } else {
        LibraryList(router: router, model: model)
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
      LibraryToolbar(
        router: router, model: model, isCompact: sizeClass != .regular,
        offersPro: dependencies.pro.isEnabled, isLinkHelpPresented: $isLinkHelpPresented)
    }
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
