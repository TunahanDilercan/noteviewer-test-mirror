import Core
import DesignSystem
import PencilKit
import SwiftUI
import UIKit

/// Writing on a note's working copy. Saving is automatic; the user only sees a message
/// (with Try Again) when the latest writing could not be saved.
struct InkScreen: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var recoveryProblem: InkSession.RestoreResult?
  /// Nothing was written since this screen opened.
  @State private var isUntouched = true
  let session: InkSession
  let documentURL: URL
  let controller: InkController

  var body: some View {
    InkDocumentView(
      documentURL: documentURL,
      session: session,
      controller: controller,
      allowsFingerDrawing: UITestSupport.isInMemory,
      pageLabel: { page, count in String(localized: .Reader.inkPageLabel(page, count)) },
      hint: { String(localized: $0.hint) }
    )
    .ignoresSafeArea(edges: .bottom)
    .overlay(alignment: .bottom) {
      if isUntouched, session.writtenPages.isEmpty { InkHintLabel(controller: controller) }
    }
    .onChange(of: session.changeCount) { withAnimation(Motion.fade) { isUntouched = false } }
    .overlay {
      if UITestSupport.isInMemory { strokeProbe }
    }
    .overlay(alignment: .top) { InkNotice(session: session) }
    .toolbar {
      if !session.recoveredPages.isEmpty {
        ToolbarItem(placement: .primaryAction) { recoverMenu }
      }
    }
    .alert(
      Text(.Reader.inkRecoverFailedTitle), isPresented: isShowingRecoveryProblem,
      presenting: recoveryProblem
    ) { _ in
    } message: { problem in
      Text(
        problem == .unreadable
          ? LocalizedStringResource.Reader.inkRecoverUnreadableMessage
          : .Reader.inkRecoverFailedMessage)
    }
    .task {
      // The working copy's PDF sits in the note's ink directory.
      await UITestInkSeed.seedIfRequested(
        session: session, directory: documentURL.deletingLastPathComponent())
    }
    .onDisappear { InkBackgroundSave.flush(session) }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active { InkBackgroundSave.flush(session) }
    }
  }

  /// UI tests only: PDFKit keeps the page canvases out of accessibility, so the stroke
  /// count of page 1 (as the session holds it) is exposed here. Never shown to users.
  private var strokeProbe: some View {
    _ = session.changeCount  // re-evaluated whenever a drawing changes
    let strokes = session.drawing(page: 0).flatMap { try? PKDrawing(data: $0) }?.strokes.count
    return Color.clear
      .allowsHitTesting(false)
      .accessibilityElement()
      .accessibilityIdentifier("ink.strokes")
      .accessibilityValue(Text(verbatim: String(strokes ?? 0)))
  }

  /// Drawings set aside by a conflict choice or an earlier restore, per page. Restoring
  /// keeps what is on the page now as another copy, so it can always be undone.
  private var recoverMenu: some View {
    Menu {
      ForEach(session.recoveredPages.sorted(), id: \.self) { page in
        Button {
          Task { await recover(page: page) }
        } label: {
          Text(.Reader.inkRecoverPage(page + 1))
        }
        .accessibilityIdentifier("ink.recover.\(page)")
      }
    } label: {
      Label {
        Text(.Reader.inkRecover)
      } icon: {
        Image(systemName: "clock.arrow.circlepath")
      }
    }
    .accessibilityIdentifier("ink.recover")
  }

  private var isShowingRecoveryProblem: Binding<Bool> {
    Binding(
      get: { recoveryProblem != nil },
      set: { if !$0 { recoveryProblem = nil } })
  }

  private func recover(page: Int) async {
    switch await session.restoreRecovered(page: page) {
    case .restored:
      controller.show(page: page)
      AccessibilityNotification.Announcement(
        String(localized: .Reader.inkRecoveredAnnouncement(page + 1))
      ).post()
    case .notSaved:
      // Shown and editable, but not on disk yet: no success. The not-saved bar (with
      // Try Again) is on screen; say so for VoiceOver too.
      controller.show(page: page)
      AccessibilityNotification.Announcement(String(localized: .Reader.inkSaveFailed)).post()
    case .nothingToRestore:
      break
    case let problem:
      recoveryProblem = problem
    }
  }
}

/// Finishes pending ink saves even when the app is leaving the foreground.
enum InkBackgroundSave {
  @MainActor
  static func flush(_ session: InkSession) {
    guard session.hasUnsavedChanges else { return }
    let task = BackgroundTaskToken()
    task.begin()
    Task { @MainActor in
      await session.flush()
      task.end()
    }
  }
}

/// A `UIApplication` background task that is ended exactly once.
@MainActor
private final class BackgroundTaskToken {
  private var identifier: UIBackgroundTaskIdentifier = .invalid

  func begin() {
    identifier = UIApplication.shared.beginBackgroundTask(withName: "Save ink") { [weak self] in
      MainActor.assumeIsolated { self?.end() }
    }
  }

  func end() {
    guard identifier != .invalid else { return }
    UIApplication.shared.endBackgroundTask(identifier)
    identifier = .invalid
  }
}
