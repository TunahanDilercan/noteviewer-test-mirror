import Core
import DesignSystem
import SwiftUI

/// Says that the latest writing is not saved, or asks which of two versions to keep.
///
/// At the top of the page: the tool picker floats above everything at the lower edge, and
/// there it lay over the buttons, so a tap on "Keep Mine" picked another tool. It lies over
/// the page instead of moving it, because it comes and goes while the user writes.
struct InkNotice: View {
  enum Kind: Equatable {
    case notSaved
    case conflict

    /// What to show after `state`; `current` while a save is running, so that the notice does
    /// not blink with every stroke when no save succeeds.
    static func next(after current: Kind?, state: InkSession.SaveState) -> Kind? {
      switch state {
      case .failed: .notSaved
      case .conflict: .conflict
      case .saving: current
      case .idle, .saved: nil
      }
    }

    fileprivate var message: LocalizedStringResource {
      switch self {
      case .notSaved: .Reader.inkSaveFailed
      case .conflict: .Reader.inkConflictMessage
      }
    }
  }

  let session: InkSession
  @State private var kind: Kind?
  @State private var failedRetries = 0
  @State private var contentHeight: CGFloat = 0

  var body: some View {
    // Not a Group: an empty Group has no view for `onChange` to run on.
    ZStack {
      if let kind {
        // As tall as its text; scrolls when large text needs more than the screen has.
        ScrollView {
          content(of: kind)
            .onGeometryChange(for: CGFloat.self) {
              $0.size.height
            } action: {
              contentHeight = $0
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: contentHeight)
        .background(
          Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: Radius.card)
        )
        .overlay {
          RoundedRectangle(cornerRadius: Radius.card).strokeBorder(.separator)
        }
        .readableContentWidth()
        .padding(Spacing.xs)
        .transition(.opacity)
      }
    }
    .onChange(of: session.saveState, initial: true) { _, state in
      let next = Kind.next(after: kind, state: state)
      guard next != kind else { return }
      withAnimation(Motion.fade) { kind = next }
      if let next { announce(next) }
    }
    .sensoryFeedback(.error, trigger: failedRetries)
  }

  @ViewBuilder
  private func content(of kind: Kind) -> some View {
    switch kind {
    case .notSaved: notSaved
    case .conflict: conflict
    }
  }

  private var notSaved: some View {
    AdaptiveStack(spacing: Spacing.s) {
      message(of: .notSaved, systemImage: "exclamationmark.triangle.fill")
      Button {
        Task { await retry() }
      } label: {
        Text(.Reader.inkRetry)
      }
      .mainActionStyle()
      .accessibilityIdentifier("ink.retry")
    }
    .padding(Spacing.s)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("ink.saveFailed")
  }

  /// Another writer saved this page first. Both versions are on disk; nothing is
  /// reported as saved until the user picks one.
  private var conflict: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      message(of: .conflict, systemImage: "exclamationmark.2")
      AdaptiveStack(spacing: Spacing.s) {
        Button {
          Task { for page in session.conflictedPages { await session.keepMine(page: page) } }
        } label: {
          Text(.Reader.inkKeepMine)
        }
        .mainActionStyle()
        .accessibilityIdentifier("ink.keepMine")
        Button {
          Task { for page in session.conflictedPages { await session.useOther(page: page) } }
        } label: {
          Text(.Reader.inkUseOther)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("ink.useOther")
      }
    }
    .padding(Spacing.s)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("ink.conflict")
  }

  private func message(of kind: Kind, systemImage: String) -> some View {
    Label {
      Text(kind.message)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: systemImage)
        .foregroundStyle(.orange)
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The notice stays when saving fails again; the user feels and hears that it did.
  private func retry() async {
    await session.flush()
    guard session.saveState == .failed else { return }
    failedRetries += 1
    announce(.notSaved)
  }

  private func announce(_ kind: Kind) {
    AccessibilityNotification.Announcement(String(localized: kind.message)).post()
  }
}
