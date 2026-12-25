import Core
import Foundation
import Observation
import Persistence
import ReaderKit
import os

/// Makes a backup file of the whole library and brings one back.
@Observable
@MainActor
final class BackupModel {
  enum Work { case making, restoring }

  enum Outcome: Equatable {
    /// How many notes could not be put into the file, and how many only without their
    /// saved quiz answers or with damaged handwriting.
    case made(failed: Int, withoutAnswers: Int, withoutInk: Int)
    case makeFailed
    case restored(added: Int, kept: Int, failed: Int, withoutAnswers: Int, withoutInk: Int)
    case notABackup
  }

  private(set) var work: Work?
  private(set) var outcome: Outcome?

  private let dependencies: AppDependencies

  init(dependencies: AppDependencies) {
    self.dependencies = dependencies
  }

  /// The file to hand to the share sheet; nil when it could not be made.
  func make(now: Date = .now) async -> URL? {
    guard work == nil else { return nil }
    work = .making
    outcome = nil
    defer { work = nil }
    // The last strokes may still be on their way to the disk.
    await dependencies.flushInk()
    let withAnswers = Set(await NoteWebData.storedIDs())
    let backup = dependencies.backup
    var file: URL?
    do {
      let url = try PDFExportLocation.makeURL(filename: Self.filename(now: now))
      file = url
      let result = try await backup.make(at: url, now: now) { id in
        guard withAnswers.contains(id) else { return nil }
        return try await NoteWebData.answers(for: id)
      }
      outcome = .made(
        failed: result.failed, withoutAnswers: result.withoutAnswers,
        withoutInk: result.withoutInk)
      return url
    } catch {
      Logger.app.error("Backup failed: \(error.logCode, privacy: .public)")
      if let file { try? FileManager.default.removeItem(at: file) }
      outcome = .makeFailed
      return nil
    }
  }

  /// Adds the notes that are missing and completes the ones that lost something.
  func restore(from url: URL) async {
    guard work == nil else { return }
    work = .restoring
    outcome = nil
    defer { work = nil }
    let isScoped = url.startAccessingSecurityScopedResource()
    defer {
      if isScoped { url.stopAccessingSecurityScopedResource() }
    }
    // A note opened on this device may have answers of its own.
    let withAnswers = Set(await NoteWebData.storedIDs())
    do {
      let result = try await dependencies.backup.restore(
        from: url, fallbackEncodings: dependencies.fallbackEncodings,
        hasAnswers: { withAnswers.contains($0) },
        answers: { id, data in try await NoteWebData.restoreAnswers(data, for: id) })
      await dependencies.notesWereRestored(
        added: result.added.map(\.id), completed: result.completed)
      outcome = .restored(
        added: result.added.count + result.completed.count, kept: result.kept,
        failed: result.failed, withoutAnswers: result.withoutAnswers,
        withoutInk: result.withoutInk)
    } catch {
      Logger.app.error("Restore failed: \(error.logCode, privacy: .public)")
      outcome = .notABackup
    }
  }

  /// `Noteviewer-2026-12-25.zip`: the date is what tells two backups apart.
  static func filename(now: Date) -> String {
    let info = Bundle.main.infoDictionary
    let name =
      info?["CFBundleDisplayName"] as? String ?? info?["CFBundleName"] as? String ?? "Backup"
    let day = now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    return "\(name)-\(day).zip"
  }
}
