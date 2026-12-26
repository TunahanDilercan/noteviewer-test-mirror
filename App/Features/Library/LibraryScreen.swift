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
  /// The system finds and restores a window made by Open in New Window by this note. It
  /// follows what the window shows; the first window has none and starts in the library.
  @Binding private var windowNoteID: UUID?
  @State private var isNoteWindow: Bool
  private let dependencies: AppDependencies
  /// Files opened in the app ("Open in…"), queued until a library is open. Nil in previews.
  private let opener: LibraryOpener<AppDependencies>?

  init(
    dependencies: AppDependencies, opener: LibraryOpener<AppDependencies>? = nil,
    windowNoteID: Binding<UUID?> = .constant(nil)
  ) {
    _windowNoteID = windowNoteID
    _isNoteWindow = State(initialValue: windowNoteID.wrappedValue != nil)
    self.dependencies = dependencies
    self.opener = opener
    let router = AppRouter()
    router.selectedNoteID = windowNoteID.wrappedValue
    _router = State(initialValue: router)
    _model = State(initialValue: LibraryModel(dependencies: dependencies, router: router))
  }

  /// The library stays visible beside or over the note on an upright iPad only while nothing
  /// is bound to the columns: even a binding to `.automatic` starts with them hidden there.
  @ViewBuilder private var columns: some View {
    if UITestSupport.hidesSidebar {
      NavigationSplitView(columnVisibility: .constant(.detailOnly)) {
        sidebar
      } detail: {
        detail
      }
    } else {
      NavigationSplitView {
        sidebar
      } detail: {
        detail
      }
    }
  }

  @ViewBuilder private var detail: some View {
    if let note = model.note(id: router.selectedNoteID) {
      // One reader per note: switching notes side by side on iPad saves the old
      // note's place (onDisappear) and starts the new one with its own zoom and place.
      ReaderScreen(
        note: note, dependencies: dependencies, actions: actions(for: note),
        isCovered: router.isPresenting
      )
      .id(note.id)
    } else {
      CenteredScrollView {
        if model.hasLoaded {
          LibraryStartView(
            router: router, model: model, isLinkHelpPresented: $isLinkHelpPresented)
        }
      }
      .acceptsDroppedNotes(importDropped)
    }
  }

  var body: some View {
    columns
      .overlay {
        if model.isReceivingLink { ReceivingNoteView() }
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
      .sheet(
        isPresented: $router.isPasteSheetPresented,
        onDismiss: { router.pastesOwnPromptReply = false }
      ) {
        PasteImportSheet { text in
          await model.importPasted(text, from: router.pastesOwnPromptReply ? .ownPrompt : .pasted)
        }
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
      .supportSheet(isPresented: $router.isSupportPresented, usage: dependencies.usage)
      .sheet(isPresented: $router.isBackupPresented) {
        BackupScreen(dependencies: dependencies) { await model.reload() }
      }
      .linkHelpAlert(isPresented: $isLinkHelpPresented, router: router)
      .userFacingErrorAlert($router.presentedError)
      .reminderPermissionAlert(isPresented: $router.isReminderPermissionMissing)
      .modifier(RatingPrompt(router: router, model: model, dependencies: dependencies))
      .modifier(NoteAlerts(router: router, model: model))
      .modifier(QuizPromptPresenter(router: router, files: dependencies.files))
      .onChange(of: dependencies.deletedNotes.latest) { _, signal in leave(signal) }
      .onChange(of: dependencies.completedNotes.latest) { _, signal in leave(signal) }
      .onChange(of: opener?.arrivals ?? 0) { importOpenedFiles() }
      // A reminder, a search result or the shortcut, also the one that launched the app.
      .onChange(of: NoteRequests.shared.waiting, initial: true) { openRequestedNote() }
      .onChange(of: model.hasLoaded) { openRequestedNote() }
      // A note arrived from another app meanwhile: it comes first, not the questions.
      .onChange(of: model.notes.isEmpty) { _, isEmpty in
        if !isEmpty { router.isWelcomePresented = false }
      }
      // The note just left is the newest one now.
      .onChange(of: router.selectedNoteID) { _, selected in
        if isNoteWindow { windowNoteID = selected }
        Task { await model.reload() }
      }
      // An error came first (a shared file that is no note): the questions waited for it.
      .onChange(of: router.presentedError == nil) { _, isGone in
        if isGone, model.hasLoaded { askWelcomeQuestions() }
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
          if let request = router.unopenedRequest {
            router.unopenedRequest = nil
            NoteRequests.shared.waiting = request
          }
          openRequestedNote()
          importOpenedFiles()
          Task { await model.refresh() }
          Task { await dependencies.pro.refresh() }
        }
      }
  }

  /// What the window shows of these notes is no longer true.
  private func leave(_ signal: NoteSignal.Signal?) {
    guard let signal else { return }
    Task { await model.leave(signal.noteIDs) }
  }

  /// Imports opened files one at a time, in order (`LibraryOpener.importPendingFiles`).
  /// Runs when a file arrives, when the library starts and when the app becomes active,
  /// which is when a file that could not be saved is tried again.
  private func importOpenedFiles() {
    // Not into a window that is not on screen; becoming active runs this again.
    guard scenePhase == .active, let opener, !opener.pendingFiles.isEmpty else { return }
    Task {
      await opener.importPendingFiles { url, isLastTry in
        await model.importFile(at: url, source: .openIn, isLastTry: isLastTry)
      }
    }
  }

  /// One after the other, like files opened in the app; the last one is shown.
  private func importDropped(_ notes: [DroppedNote]) {
    Task {
      for note in notes {
        await model.importFile(at: note.url, source: .filePicker)
        await note.discard()
      }
    }
  }

  private func openRequestedNote() {
    // Only the window in use takes it.
    guard scenePhase == .active, model.hasLoaded, let request = NoteRequests.shared.waiting
    else { return }
    NoteRequests.shared.waiting = nil
    Task {
      // Another window may have added it, or opened another one since.
      let (note, isCurrent) = await model.find(request)
      if let note {
        router.show(note.id)
      } else if !isCurrent {
        // The library could not be read now: tried again when the app becomes active.
        router.unopenedRequest = request
      }
    }
  }

  private func askWelcomeQuestions() {
    guard UITestSupport.allowsWelcome, !wasWelcomeAsked, router.presentedError == nil else {
      return
    }
    if WelcomeRule.shouldAsk(
      wasAskedBefore: wasWelcomeAsked, noteCount: model.notes.count,
      isOpeningFile: !(opener?.pendingFiles.isEmpty ?? true) || model.isReceivingLink
        || NoteRequests.shared.waiting != nil,
      hasWaitingShares: model.hasWaitingShares)
    {
      router.isWelcomePresented = true
    }
    // Counted at once: a second window must not ask too, and someone who started without
    // the questions is not asked weeks later, once the library happens to be empty.
    wasWelcomeAsked = true
  }

  /// Answered, skipped or swiped away. What the user chose opens.
  private func welcomeEnded() {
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
      rename: { router.renamingNote = note },
      move: { router.movingNote = note },
      makeQuiz: { router.quizNote = note },
      delete: { router.deletingNote = note },
      reminderFailed: { outcome in
        if outcome == .notAllowed {
          router.isReminderPermissionMissing = true
        } else {
          router.present(.reminderFailure)
        }
      })
  }

  private var sidebar: some View {
    Group {
      if model.hasLoaded && model.notes.isEmpty {
        // Scrollable, so large text sizes and long translations never get clipped.
        CenteredScrollView {
          VStack {
            if model.hasWaitingShares {
              WaitingSharesNotice(model: model)
                .padding()
                .background(
                  Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: Radius.card)
                )
                .padding()
            }
            if sizeClass == .regular {
              // The ways to add a note are beside it (`LibraryStartView`).
              // In full strength: secondary text is too faint on the sidebar's glass.
              Text(.Library.emptyTitle)
                .padding()
                .accessibilityIdentifier("library.emptySidebar")
            } else {
              EmptyLibraryView(
                router: router, model: model, isLinkHelpPresented: $isLinkHelpPresented)
            }
          }
        }
      } else {
        LibraryList(router: router, model: model)
      }
    }
    .acceptsDroppedNotes(importDropped)
    .navigationTitle(Text(.Library.title))
    // On its own line: beside the buttons of the iPad sidebar it was cut to one letter.
    .navigationBarTitleDisplayMode(.large)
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
