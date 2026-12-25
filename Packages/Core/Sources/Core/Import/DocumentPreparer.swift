import Foundation

/// Raw input from any entry point (Open in, file picker, share extension, paste).
public enum ImportPayload: Sendable, Equatable {
  /// File bytes and the original file name.
  case file(Data, filename: String?)
  /// Pasted or shared text, possibly an AI answer around the HTML.
  case text(String)
}

/// Everything needed to store a note, computed without touching storage.
public struct PreparedDocument: Sendable, Equatable {
  /// The bytes shared back out ("original.html").
  public var original: Data
  /// The sandboxed copy the reader loads ("render.html").
  public var render: String
  /// Empty when the document has no title and no usable file name.
  public var title: String
  public var filename: String?
  public var language: String?
  /// Whether the render copy still asks for something the app does not carry.
  public var requiresNetwork: Bool
  /// Set when the file does not say its encoding and the user's language decided it.
  /// Kept with the note, so it is read the same way after the language changed.
  public var guessedEncoding: String.Encoding?
}

/// Decides whether input can become a note and prepares it (decode → find the document
/// → inspect → sandbox). Pure, so the share extension can reject content *before*
/// telling the user it was saved, and the app imports with exactly the same rules.
public enum DocumentPreparer {
  public static func prepare(
    _ payload: ImportPayload,
    fallbackEncodings: [String.Encoding] = [.windowsCP1252],
    maxBytes: Int = DocumentDecoder.defaultMaxBytes
  ) throws(CoreError) -> PreparedDocument {
    let text: String
    let rawBytes: Data?
    let filename: String?
    var guessedEncoding: String.Encoding?

    switch payload {
    case .file(let data, let name):
      let decoded = try DocumentDecoder.decode(
        data, fallbackEncodings: fallbackEncodings, maxBytes: maxBytes)
      text = decoded.text
      if decoded.source == .fallback { guessedEncoding = decoded.encoding }
      rawBytes = data
      filename = name
    case .text(let value):
      let size = value.utf8.count
      guard size <= maxBytes else { throw .tooLarge(byteCount: size, limit: maxBytes) }
      text = value
      rawBytes = nil
      filename = nil
    }

    guard let document = HTMLDocumentExtractor.extract(from: text) else {
      let kind = ContentClassifier.classify(text)
      throw kind == .empty ? .emptyInput : .notHTMLDocument(kind: kind)
    }

    // A received file is shared back byte for byte (encoding, BOM, comments after
    // </html> and line endings included); extraction only shapes the render copy.
    // Pasted or shared text becomes a clean page, since the prose around it is not a note.
    let original = rawBytes ?? textFile(document)
    // What is stored must pass the same limit when it is read again.
    guard original.count <= maxBytes else {
      throw .tooLarge(byteCount: original.count, limit: maxBytes)
    }
    let render = SandboxPreparer.prepare(document)

    return PreparedDocument(
      original: original,
      render: render,
      title: DocumentInspector.title(of: document, fallbackFilename: filename) ?? "",
      filename: filename,
      language: DocumentInspector.language(of: document),
      requiresNetwork: DependencyScanner.requiresNetwork(DependencyScanner.scan(render)),
      guessedEncoding: guessedEncoding
    )
  }

  /// The file a pasted or shared page becomes: UTF-8. The page inside may still declare
  /// the encoding it once had (or none), and would then be misread when it is decoded
  /// again, here or by the friend it is sent to. A byte order mark settles it: browsers
  /// and `DocumentDecoder` read it before any declaration.
  private static func textFile(_ document: String) -> Data {
    let bytes = Data(document.utf8)
    let readsAsUTF8 =
      document.utf8.allSatisfy { $0 < 0x80 } || DocumentDecoder.declaredEncoding(in: bytes) == .utf8
    return readsAsUTF8 ? bytes : Data([0xEF, 0xBB, 0xBF]) + bytes
  }
}
