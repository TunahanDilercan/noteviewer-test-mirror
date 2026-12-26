import Core
import DesignSystem
import Persistence
import ReaderKit
import SwiftUI
import WebKit
import os

/// The selected note in the sandboxed reader, with share, zoom, find and reset.
struct ReaderScreen: View {
  private enum Phase {
    case preparing
    case ready(WKContentRuleList)
    case unavailable
    case resetting
  }

  let note: NoteSummary
  let dependencies: AppDependencies
  let actions: ReaderNoteActions
  /// The library shows a sheet or a question over the note.
  let isCovered: Bool

  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.horizontalSizeClass) private var sizeClass
  @State private var phase: Phase = .preparing
  @State private var controller = ReaderController()
  @State private var reloadToken = 0
  @State private var pageZoom: Double
  @State private var position: ReadingPosition
  @State private var hasCrashed = false
  @State private var hasLoadFailed = false
  @State private var isRepairing = false
  @State private var pdfError: PresentedError?
  @State private var externalLink: URL?
  @State private var exportedPDF: ExportedFile?
  @State private var isProSheetPresented = false
  /// Phase 1P: writing on the note's fixed-layout working copy instead of the live page.
  @State private var isWriting = false
  /// The note opened on its writing once; after that the user chooses the view.
  @State private var hasOpenedWriting = false
  @State private var isPreparingInk = false
  @State private var isPageLoaded = false
  @State private var isInkLoadFailed = false
  @State private var inkController = InkController()
  @State private var places = WritingPlaceKeeper()

  init(
    note: NoteSummary, dependencies: AppDependencies, actions: ReaderNoteActions, isCovered: Bool
  ) {
    self.note = note
    self.dependencies = dependencies
    self.actions = actions
    self.isCovered = isCovered
    _pageZoom = State(initialValue: note.pageZoom)
    _position = State(initialValue: ReadingPosition(libraryValue: note.scrollPosition))
  }

  var body: some View {
    content
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      // Beside undo and redo a narrow bar has room for a letter or two of the title; the
      // More menu starts with the whole name.
      .toolbar(removing: isCompact && isWriting ? .title : nil)
      .toolbar { toolbarContent }
      .task(id: note.id) { await prepare() }
      .onChange(of: pageZoom) { _, zoom in saveReadingState(zoom: zoom) }
      .onDisappear { saveReadingState(zoom: pageZoom) }
      // Leaving the app (then maybe closing it) must keep the place too.
      .onChange(of: scenePhase) { _, newPhase in
        if newPhase != .active { saveReadingState(zoom: pageZoom) }
      }
      .onChange(of: isCovered || isPresenting, initial: true) { _, isCovered in
        inkController.isCovered = isCovered
      }
      .sheet(item: $exportedPDF) { file in ShareSheet(items: [file.url]) }
      .userFacingErrorAlert($pdfError)
      .alert(Text(.Reader.inkLoadFailedTitle), isPresented: $isInkLoadFailed) {
        Button {
          Task { await startWriting() }
        } label: {
          Text(.Reader.inkRetry)
        }
        Button(role: .cancel) {
        } label: {
          Text(.Reader.cancel)
        }
      } message: {
        Text(.Reader.inkLoadFailedMessage)
      }
      .sheet(isPresented: $isProSheetPresented) {
        ProScreen(store: dependencies.pro, wanted: .pdfExport)
      }
      .externalLinkDialog($externalLink)
  }

  // MARK: - Content

  @ViewBuilder
  private var content: some View {
    switch phase {
    case .preparing, .resetting:
      ProgressView()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .unavailable:
      InlineMessage(
        systemImage: "exclamationmark.triangle",
        title: Text(.Reader.unavailableTitle),
        message: Text(.Reader.unavailableMessage)
      ) {
        Button {
          Task { await prepare() }
        } label: {
          Text(.Errors.tryAgainAction)
        }
        .mainActionStyle()
      }
      .readableContentWidth()
      .padding()
      .frame(maxHeight: .infinity)
    case .ready(let rules):
      ZStack {
        // The live page stays loaded underneath, so returning to it keeps quiz answers,
        // scripts and the reading position exactly as they were.
        webView(rules: rules)
          // The page's own colour goes on behind the home indicator; WebKit keeps its text
          // and its fixed bars above it.
          .ignoresSafeArea(.container, edges: .bottom)
          .overlay {
            if hasLoadFailed {
              ReaderLoadFailedCard(isRepairing: isRepairing) {
                Task { await reloadAfterFailure() }
              }
            } else if hasCrashed {
              ReaderCrashCard {
                hasCrashed = false
                reloadToken += 1
              }
            }
            if UITestSupport.recordsOpenedLinks { OpenedLinksProbe() }
          }
          .safeAreaInset(edge: .top) { if note.requiresNetwork { ReaderOnlineNotice() } }
          .opacity(isWriting ? 0 : 1)
          .allowsHitTesting(!isWriting)
          .accessibilityHidden(isWriting)
        if isWriting, let url = inkSession.documentURL {
          InkScreen(session: inkSession, documentURL: url, controller: inkController)
        }
        if isPreparingInk { PreparingPagesLabel() }
      }
    }
  }

  private func webView(rules: WKContentRuleList) -> some View {
    let files = dependencies.files
    return NoteWebView(
      noteID: note.id,
      pageZoom: pageZoom,
      contentRules: rules,
      contentSecurityPolicy: SandboxPolicy.offline.contentSecurityPolicy,
      strings: ReaderStrings(
        ok: String(localized: .Reader.ok), cancel: String(localized: .Reader.cancel),
        stopDialogs: String(localized: .Reader.stopDialogs)),
      controller: controller,
      reloadToken: reloadToken,
      resolveRender: ReaderRepair.resolver(files: files, encodings: dependencies.fallbackEncodings),
      onEvent: handle
    )
    .id(note.id)
  }

  // MARK: - Toolbar

  private var inkSession: InkSession { dependencies.inkSession(for: note.id) }

  private var title: Text {
    note.title.isEmpty ? Text(.Library.untitled) : Text(verbatim: note.title)
  }

  private var isCompact: Bool { sizeClass != .regular }

  /// Something of the reader's own is shown over the note.
  private var isPresenting: Bool {
    exportedPDF != nil || pdfError != nil || isProSheetPresented || externalLink != nil
  }

  private var toolbarContent: some ToolbarContent {
    ReaderToolbar(
      isCompact: isCompact, isWriting: isWriting, isPreparing: isPreparingInk,
      controller: inkController, start: { Task { await startWriting() } }, stop: stopWriting,
      shareMarked: shareMarkedPDF
    ) {
      originalShareLink
    } more: {
      moreMenu
    }
  }

  private var moreMenu: some View {
    let isShareInMenu = isCompact && isWriting
    let share: (() -> Void)? = isShareInMenu ? { shareMarkedPDF() } : nil
    let name = note.title.isEmpty ? String(localized: .Library.untitled) : note.title
    return ReaderMoreMenu(
      title: isCompact ? name : nil, isWriting: isWriting, shareMarked: share,
      pageZoom: $pageZoom, canExportPDF: dependencies.pro.canUseProFeatures,
      isFavorite: note.isFavorite, actions: actions,
      reminder: ReviewReminderMenu(
        reminders: dependencies.reminders, noteID: note.id, title: name,
        onFailure: actions.reminderFailed),
      find: { controller.showFind() }, exportPDF: { exportPDF() },
      resetAnswers: { Task { await resetAnswers() } })
  }

  @ViewBuilder private var originalShareLink: some View {
    let url = dependencies.files.originalURL(for: note.id)
    if UITestSupport.sharesFile {
      Button {
        exportedPDF = ExportedFile(url: url)
      } label: {
        Text(.Reader.share)
      }
      .accessibilityIdentifier("reader.share")
    } else {
      ShareLink(
        item: NoteFile(url: url, filename: note.shareFilename), preview: SharePreview(title)
      ) {
        Label {
          Text(.Reader.share)
        } icon: {
          Image(systemName: "square.and.arrow.up")
        }
      }
      .accessibilityIdentifier("reader.share")
    }
  }

  // MARK: - Actions

  private func prepare() async {
    phase = .preparing
    // The library's copy of the note can be older than the last saved place (it is
    // not reloaded when the reader closes), so read the stored state first.
    // Until this read finishes nothing is saved (`ReadingPosition.offsetToSave`), so
    // leaving at once cannot write the old library value over a newer place.
    let stored = try? await dependencies.repository.note(id: note.id)
    position.refresh(fromStore: stored?.scrollPosition)
    if let stored, stored.pageZoom != pageZoom { pageZoom = stored.pageZoom }
    await openWritingIfAny()
    do {
      phase = .ready(try await ContentRules.offline())
    } catch {
      phase = .unavailable
    }
    try? await dependencies.repository.update(id: note.id, .opened(at: .now))
    dependencies.usage.count { $0.opened(note.id) }
  }

  /// A note with handwriting opens showing it, on the page written last. Interactive
  /// Page is one tap away; the live page loads underneath meanwhile.
  private func openWritingIfAny() async {
    guard !hasOpenedWriting else { return }
    let session = inkSession
    await session.load()
    // Coming right back (or a second window) while the first stroke is being saved.
    await session.flush()
    let hasWriting = session.lastWrittenPage != nil
    if session.loadState == .failed || (hasWriting && !session.canOpenPages) {
      isInkLoadFailed = true
    } else if hasWriting {
      places.open(inkController, session: session, reading: nil)
      isWriting = true
    }
    hasOpenedWriting = true
  }

  private func handle(_ event: ReaderEvent) {
    switch event {
    case .externalLinkRequested(let url): externalLink = url
    case .contentProcessTerminated:
      hasCrashed = true
      pageWillReload(from: controller.offsetBeforeCrash)
    case .loaded:
      hasCrashed = false
      hasLoadFailed = false
      isPageLoaded = true
      // A page that reloaded itself (a quiz starting over) keeps the place it chose.
      let needsRestore = !position.isApplied
      Task {
        if needsRestore, await restoreReadingPosition() == .userMoved { places.stopWaiting() }
        await followWriting()
      }
    case .failed:
      hasLoadFailed = true
      isPageLoaded = false
    }
  }

  /// The page is about to be loaded again: its place is kept, and it cannot be written on
  /// until it is back (the working copy would keep a half-built page for good).
  private func pageWillReload(from offset: Double) {
    position.pageWillReload(current: offset)
    isPageLoaded = false
  }

  /// Rebuilds the render copy from the original, then reloads the same note. Never
  /// imports anything, so retrying cannot create a second note.
  private func reloadAfterFailure() async {
    guard !isRepairing else { return }
    isRepairing = true
    pageWillReload(from: controller.scrollOffset)
    defer { isRepairing = false }
    let files = dependencies.files
    let id = note.id
    let encodings = dependencies.fallbackEncodings
    do {
      try await ReaderRepair.regenerateRender(files: files, id: id, encodings: encodings)
    } catch {
      Logger.app.error("Render repair failed: \(error.logCode, privacy: .public)")
    }
    hasLoadFailed = false
    reloadToken += 1
  }

  /// The web view must be gone before its data store can be removed.
  private func resetAnswers() async {
    guard case .ready(let rules) = phase else { return }
    pageWillReload(from: controller.scrollOffset)
    phase = .resetting
    try? await Task.sleep(for: .milliseconds(300))
    do {
      try await NoteWebData.remove(for: note.id)
    } catch {
      Logger.app.error("Reset failed: \(error.logCode, privacy: .public)")
      pdfError = PresentedError(error: .resetFailure)
    }
    reloadToken += 1
    phase = .ready(rules)
  }

  /// Opens the note's working copy, laying it out from the live page the first time.
  /// An existing copy is reused, so earlier ink stays on the same diagram.
  private func startWriting() async {
    guard !isPreparingInk else { return }
    isPreparingInk = true
    defer { isPreparingInk = false }
    let reading = readingPlace
    let session = inkSession
    await session.load()
    // Stored ink that cannot be read is never replaced by a new, empty copy.
    guard session.loadState == .loaded else {
      isInkLoadFailed = true
      return
    }
    guard await session.prepareWorkingCopy(from: controller, page: { livePage }) else {
      pdfError = PresentedError(error: .inkPrepareFailure)
      return
    }
    guard session.canOpenPages else {
      isInkLoadFailed = true
      return
    }
    places.open(inkController, session: session, reading: reading ?? readingPlace)
    isWriting = true
  }

  private var livePage: LivePage {
    if hasLoadFailed || hasCrashed { return .failed }
    return isPageLoaded && !controller.isLoading ? .loaded : .loading
  }

  /// Where the student is on the live page; nil while it is not ready. Until the saved
  /// place is back on screen, that one counts.
  private var readingPlace: ReadingPlace? {
    guard isPageLoaded, let offset = position.offsetToSave(current: controller.scrollOffset)
    else { return nil }
    return controller.place(atOffset: offset)
  }

  /// Back to the live, interactive page; ink still being saved is finished first.
  private func stopWriting() {
    if places.close(inkController, reader: controller, reading: readingPlace) {
      position.userTookOver()
    }
    inkController.stop()
    isWriting = false
    InkBackgroundSave.flush(inkSession)
  }

  /// The writing view was left while the page was still loading: now the page can go to
  /// the place the student wrote on.
  private func followWriting() async {
    for _ in 0..<20 where places.isWaitingForPage {
      switch places.pageIsReady(controller, reading: readingPlace) {
      case .notReady?: try? await Task.sleep(for: .milliseconds(150))
      case nil: return
      default: return position.userTookOver()
      }
    }
    places.stopWaiting()
  }

  /// Restores the saved position once the page had a moment to lay out.
  private func restoreReadingPosition() async -> ScrollRestoreOutcome {
    let target = position.saved
    guard target > 0 else {
      position.markApplied()
      return .reached
    }
    let controller = self.controller
    let restorer =
      UITestSupport.restoreDelay.map { ScrollRestorer(interval: $0) } ?? ScrollRestorer()
    let outcome = await restorer.run(
      target: target,
      currentOffset: { controller.scrollOffset },
      scroll: { controller.restoreScroll(to: $0) },
      wait: { try? await Task.sleep(for: $0) })
    switch outcome {
    case .reached: position.markApplied()
    case .userMoved: position.userTookOver()
    // Not reached: the saved place stays the one that is stored on leaving.
    case .gaveUp: break
    }
    return outcome
  }

  /// Shares the working copy with the handwriting drawn on it (what is on screen, even
  /// if the last stroke is still being saved). Free: it is how writing on a note is sent.
  private func shareMarkedPDF() {
    let session = inkSession
    let result = MarkedPDF.render(document: inkController.document) { session.drawing(page: $0) }
    guard case .success(let data) = result else {
      pdfError = PresentedError(error: UserFacingError(markedPDF: result))
      return
    }
    let filename = note.markedPDFFilename
    Task { await offer(data, filename: filename) }
  }

  /// Writes a PDF to a temporary file and opens the share sheet with it.
  private func offer(_ pdf: Data, filename: String) async {
    do {
      exportedPDF = ExportedFile(url: try await PDFExportLocation.write(pdf, filename: filename))
      dependencies.usage.madePDF()
    } catch {
      // The description would name the file, which is the note's title.
      Logger.app.error("PDF export failed: \(error.logCode, privacy: .public)")
      pdfError = PresentedError(error: .pdfFailure)
    }
  }

  private func exportPDF() {
    guard dependencies.pro.canUseProFeatures else {
      isProSheetPresented = true
      return
    }
    let filename = note.pdfFilename
    Task {
      guard let data = await controller.pagedPDF() else {
        pdfError = PresentedError(error: .pdfFailure)
        return
      }
      await offer(data, filename: filename)
    }
  }

  private func saveReadingState(zoom: Double) {
    let repository = dependencies.repository
    let id = note.id
    guard let scroll = position.offsetToSave(current: controller.scrollOffset) else { return }
    Task {
      try? await repository.update(id: id, .readingState(scrollPosition: scroll, pageZoom: zoom))
    }
  }
}
