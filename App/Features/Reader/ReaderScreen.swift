import Core
import DesignSystem
import PDFKit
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

  @Environment(\.scenePhase) private var scenePhase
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
  @State private var isConfirmingReset = false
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

  init(note: NoteSummary, dependencies: AppDependencies) {
    self.note = note
    self.dependencies = dependencies
    _pageZoom = State(initialValue: note.pageZoom)
    _position = State(initialValue: ReadingPosition(libraryValue: note.scrollPosition))
  }

  var body: some View {
    content
      .navigationTitle(note.title.isEmpty ? Text(.Library.untitled) : Text(verbatim: note.title))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { toolbarContent }
      .task(id: note.id) { await prepare() }
      .onChange(of: pageZoom) { _, zoom in saveReadingState(zoom: zoom) }
      .onDisappear { saveReadingState(zoom: pageZoom) }
      // Leaving the app (then maybe closing it) must keep the place too.
      .onChange(of: scenePhase) { _, newPhase in
        if newPhase != .active { saveReadingState(zoom: pageZoom) }
      }
      .sheet(item: $exportedPDF) { file in ActivitySheet(items: [file.url]) }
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
        ProScreen(store: dependencies.pro)
      }
      .confirmationDialog(
        Text(.Reader.openLinkTitle),
        isPresented: Binding(
          get: { externalLink != nil }, set: { if !$0 { externalLink = nil } }),
        titleVisibility: .visible,
        presenting: externalLink
      ) { url in
        Button {
          ExternalLinkOpener.open(url)
        } label: {
          Text(.Reader.openAction)
        }
        Button(role: .cancel) {
        } label: {
          Text(.Reader.cancel)
        }
      } message: { url in
        Text(.Reader.openLinkMessage(url.host() ?? url.absoluteString))
      }
      .confirmationDialog(
        Text(.Reader.resetConfirmTitle), isPresented: $isConfirmingReset,
        titleVisibility: .visible
      ) {
        Button(role: .destructive) {
          Task { await resetAnswers() }
        } label: {
          Text(.Reader.resetAction)
        }
      } message: {
        Text(.Reader.resetConfirmMessage)
      }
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
        .buttonStyle(.borderedProminent)
      }
      .readableContentWidth()
      .padding()
      .frame(maxHeight: .infinity)
    case .ready(let rules):
      ZStack {
        // The live page stays loaded underneath, so returning to it keeps quiz answers,
        // scripts and the reading position exactly as they were.
        webView(rules: rules)
          .overlay {
            if hasLoadFailed {
              loadFailedCard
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

  private var loadFailedCard: some View {
    InlineMessage(
      systemImage: "exclamationmark.triangle",
      title: Text(.Reader.loadFailedTitle),
      message: Text(.Reader.loadFailedMessage)
    ) {
      Button {
        Task { await reloadAfterFailure() }
      } label: {
        if isRepairing {
          ProgressView()
        } else {
          Text(.Reader.reload)
        }
      }
      .buttonStyle(.borderedProminent)
      .disabled(isRepairing)
      .accessibilityIdentifier("reader.reload")
    }
    .readableContentWidth()
    .padding()
    .accessibilityIdentifier("reader.loadFailed")
  }

  // MARK: - Toolbar

  private var inkSession: InkSession { dependencies.inkSession(for: note.id) }

  @ToolbarContentBuilder
  private var toolbarContent: some ToolbarContent {
    ToolbarItemGroup(placement: .primaryAction) {
      InkToolbarButtons(
        isWriting: isWriting, isPreparing: isPreparingInk, controller: inkController,
        start: { Task { await startWriting() } }, stop: stopWriting,
        shareMarked: shareMarkedPDF)
      // While writing, sharing sends the page with the handwriting (above); the original
      // file is shared from the interactive page.
      if !isWriting {
        originalShareLink
        ReaderMoreMenu(
          pageZoom: $pageZoom, canExportPDF: dependencies.pro.canUseProFeatures,
          find: { controller.showFind() }, exportPDF: { exportPDF() },
          resetAnswers: { isConfirmingReset = true })
      }
    }
  }

  private var originalShareLink: some View {
    ShareLink(
      item: NoteFile(
        url: dependencies.files.originalURL(for: note.id), filename: note.shareFilename),
      preview: SharePreview(
        note.title.isEmpty ? Text(.Library.untitled) : Text(verbatim: note.title))
    ) {
      Label {
        Text(.Reader.share)
      } icon: {
        Image(systemName: "square.and.arrow.up")
      }
    }
    .accessibilityIdentifier("reader.share")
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
  }

  /// A note with handwriting opens showing it, on the page written last. Interactive
  /// Page is one tap away; the live page loads underneath meanwhile.
  private func openWritingIfAny() async {
    guard !hasOpenedWriting else { return }
    let session = inkSession
    await session.load()
    // Coming right back (or a second window) while the first stroke is being saved.
    await session.flush()
    if session.loadState == .failed {
      isInkLoadFailed = true
    } else if session.lastWrittenPage != nil {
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
      if !position.isApplied { restoreReadingPosition() }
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
      Logger.app.error("Render repair failed: \(error.localizedDescription, privacy: .public)")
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
    let session = inkSession
    await session.load()
    // Stored ink that cannot be read is never replaced by a new, empty copy.
    guard session.loadState == .loaded else {
      isInkLoadFailed = true
      return
    }
    if session.workingCopy == nil {
      guard isPageLoaded, !controller.isLoading, let pdf = await controller.pagedPDF(),
        let document = PDFDocument(data: pdf), let first = document.page(at: 0)
      else {
        pdfError = PresentedError(error: .inkPrepareFailure)
        return
      }
      let size = first.bounds(for: .mediaBox).size
      do {
        try await session.createWorkingCopy(
          document: pdf, pageCount: document.pageCount,
          pageSize: InkSize(width: size.width, height: size.height))
      } catch {
        Logger.app.error("Working copy failed: \(error.logCode, privacy: .public)")
        pdfError = PresentedError(error: .inkPrepareFailure)
        return
      }
    }
    isWriting = true
  }

  /// Back to the live, interactive page; ink still being saved is finished first.
  private func stopWriting() {
    inkController.stop()
    isWriting = false
    InkBackgroundSave.flush(inkSession)
  }

  /// Restores the saved position once the page had a moment to lay out.
  private func restoreReadingPosition() {
    let target = position.saved
    guard target > 0 else {
      position.markApplied()
      return
    }
    let controller = self.controller
    let restorer =
      UITestSupport.restoreDelay.map { ScrollRestorer(interval: $0) } ?? ScrollRestorer()
    Task {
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
    }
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
    let base = (note.shareFilename as NSString).deletingPathExtension
    let filename = String(localized: .Reader.inkMarkedFilename(base)) + ".pdf"
    Task {
      do {
        exportedPDF = ExportedFile(url: try await PDFExportLocation.write(data, filename: filename))
      } catch {
        // The description would name the file, which is the note's title.
        Logger.app.error("Marked PDF failed: \(error.logCode, privacy: .public)")
        pdfError = PresentedError(error: .pdfFailure)
      }
    }
  }

  private func exportPDF() {
    guard dependencies.pro.canUseProFeatures else {
      isProSheetPresented = true
      return
    }
    let filename = (note.shareFilename as NSString).deletingPathExtension + ".pdf"
    Task {
      guard let data = await controller.pagedPDF() else {
        pdfError = PresentedError(error: .pdfFailure)
        return
      }
      do {
        exportedPDF = ExportedFile(url: try await PDFExportLocation.write(data, filename: filename))
      } catch {
        Logger.app.error("PDF export failed: \(error.logCode, privacy: .public)")
        pdfError = PresentedError(error: .pdfFailure)
      }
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
