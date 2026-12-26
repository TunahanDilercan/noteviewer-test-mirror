import Core
import Foundation

/// A localized error the user can act on: title, message and one recovery action.
///
/// Packages return typed errors; only the app layer turns them into text (docs/13 §7).
struct UserFacingError: Sendable {
  enum Recovery: Sendable, Equatable {
    /// Copy the "make a single-file HTML page" prompt for the user's AI tool.
    case copyAIPrompt
    /// Run the failed action again.
    case tryAgain
    /// Nothing to do but acknowledge.
    case dismiss

    var title: LocalizedStringResource {
      switch self {
      case .copyAIPrompt: .Errors.copyPromptAction
      case .tryAgain: .Errors.tryAgainAction
      case .dismiss: .Errors.okAction
      }
    }
  }

  let title: LocalizedStringResource
  let message: LocalizedStringResource
  let recovery: Recovery
}

extension UserFacingError {
  /// The PDF could not be rendered or written.
  static let pdfFailure = UserFacingError(
    title: .Reader.pdfFailedTitle, message: .Reader.pdfFailedMessage, recovery: .dismiss)

  /// Share with Handwriting stopped: a page or its handwriting could not be read, so the
  /// PDF would have been incomplete. Says which page; nothing was shared or deleted.
  init(markedPDF result: Result<Data, MarkedPDFError>) {
    switch result {
    case .failure(.unreadablePage(let index)):
      self.init(
        title: .Reader.markedPDFFailedTitle, message: .Reader.markedPDFPageMessage(index + 1),
        recovery: .dismiss)
    case .failure(.unreadableInk(let index)):
      self.init(
        title: .Reader.markedPDFFailedTitle, message: .Reader.markedPDFInkMessage(index + 1),
        recovery: .dismiss)
    case .failure(.noPages), .failure(.incomplete), .success:
      self = .pdfFailure
    }
  }

  /// The fixed-layout working copy for writing on the note could not be made.
  static let inkPrepareFailure = UserFacingError(
    title: .Reader.inkPrepareFailedTitle, message: .Reader.inkPrepareFailedMessage,
    recovery: .dismiss)

  /// The note's saved answers are still there.
  static let resetFailure = UserFacingError(
    title: .Reader.resetFailedTitle, message: .Reader.resetFailedMessage, recovery: .dismiss)

  /// A file could not be read from where it lies, or is gone.
  static let openFailure = UserFacingError(
    title: .Errors.unreadableTitle, message: .Errors.openFailedMessage, recovery: .dismiss)

  /// The note behind a link did not come: no internet, or it is gone.
  static let linkFailure = UserFacingError(
    title: .Errors.linkFailedTitle, message: .Errors.linkFailedMessage, recovery: .dismiss)

  /// Writing the note's files or record failed.
  static let storageFailure = UserFacingError(
    title: .Errors.storageTitle, message: .Errors.storageMessage, recovery: .dismiss)

  /// A note could not be deleted; it is still in the library.
  static let deleteFailure = UserFacingError(
    title: .Errors.deleteTitle, message: .Errors.deleteMessage, recovery: .dismiss)

  /// The system did not take the review reminder.
  static let reminderFailure = UserFacingError(
    title: .Errors.reminderTitle, message: .Errors.reminderMessage, recovery: .dismiss)

  init(_ error: CoreError) {
    switch error {
    case .emptyInput:
      self.init(
        title: .Errors.emptyFileTitle, message: .Errors.emptyFileMessage, recovery: .dismiss)
    case .notHTMLDocument(let kind):
      self.init(title: .Errors.notPageTitle, message: Self.hint(for: kind), recovery: .copyAIPrompt)
    case .undecodable:
      self.init(
        title: .Errors.unreadableTitle, message: .Errors.unreadableMessage, recovery: .dismiss)
    case .tooLarge(let byteCount, let limit):
      self.init(
        title: .Errors.tooLargeTitle,
        message: .Errors.tooLargeMessage(Self.size(limit), Self.size(byteCount)),
        recovery: .dismiss
      )
    }
  }

  private static func hint(for kind: ContentKind) -> LocalizedStringResource {
    switch kind {
    case .htmlFragment: .Errors.fragmentMessage
    case .jsxSource: .Errors.jsxMessage
    case .markdown: .Errors.markdownMessage
    case .plainText, .empty, .htmlDocument: .Errors.plainTextMessage
    }
  }

  private static func size(_ bytes: Int) -> String {
    Int64(bytes).formatted(.byteCount(style: .file))
  }
}
