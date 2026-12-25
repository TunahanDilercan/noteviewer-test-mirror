import Core
import DesignSystem
import PDFKit
import Persistence
import ReaderKit
import SwiftUI
import os

/// Whether the live page can be laid out on paper.
enum LivePage {
  case loading
  case loaded
  case failed
}

extension InkSession {
  /// Lays the live page out on paper as the note's working copy. An existing copy is
  /// reused, so earlier ink stays on the same diagram. A page that is still loading is
  /// waited for: choosing Write early is no mistake.
  /// - Returns: whether there is a working copy to write on.
  func prepareWorkingCopy(
    from reader: ReaderController, patience: Duration = .seconds(20), page: () -> LivePage
  ) async -> Bool {
    guard workingCopy == nil else { return true }
    let deadline = ContinuousClock.now + patience
    while page() == .loading, ContinuousClock.now < deadline {
      do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
    }
    guard page() == .loaded, let pdf = await reader.pagedPDF(),
      let document = PDFDocument(data: pdf), let first = document.page(at: 0)
    else { return false }
    let size = first.bounds(for: .mediaBox).size
    do {
      try await createWorkingCopy(
        document: pdf, pageCount: document.pageCount,
        pageSize: InkSize(width: size.width, height: size.height))
      return true
    } catch {
      Logger.app.error("Working copy failed: \(error.logCode, privacy: .public)")
      return false
    }
  }

  /// Whether the pages can be read. A damaged file would show an empty screen, as if the
  /// writing were gone.
  var canOpenPages: Bool {
    guard let documentURL, let document = PDFDocument(url: documentURL) else { return false }
    return document.pageCount > 0
  }
}

/// Says that Write was understood while the pages are being laid out. Most notes are
/// ready before it would appear.
struct PreparingPagesLabel: View {
  @State private var isVisible = false

  var body: some View {
    ZStack {
      if isVisible {
        HStack(spacing: Spacing.s) {
          ProgressView()
          Text(.Reader.inkPreparing)
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.m)
        .background(.regularMaterial, in: .rect(cornerRadius: Radius.box))
        .padding(Spacing.m)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ink.preparing")
      }
    }
    .allowsHitTesting(false)
    .task {
      guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
      isVisible = true
      AccessibilityNotification.Announcement(String(localized: .Reader.inkPreparing)).post()
    }
  }
}
