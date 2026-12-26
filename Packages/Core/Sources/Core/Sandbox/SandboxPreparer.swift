/// Produces the render copy of a note: the original document with a security prefix, and
/// with libraries the app carries read from the app instead of a CDN.
///
/// The prefix goes right after the DOCTYPE, before anything the document contains, so
/// the policy is in force before the first script runs. A second CSP from the document
/// can only restrict further, never relax ours. Port of webapp `prepareSiteForSandbox`
/// without the CDN allow-list and the storage shim (each note gets a real origin).
public enum SandboxPreparer {
  /// Bump when the prefix changes, so stored render copies are regenerated
  /// (`isCurrent`). 2: print rule for diagrams and the version marker. 3: bundled
  /// libraries (`OfflineLibrary`). 4: Turkish text in a PDF can be searched and copied.
  /// 5: Bulgarian text too. 6: Serbian. 7: bundled Chart.js and Tailwind.
  /// 8: headings stay whole and with their text.
  public static let version = 9

  /// Names the prefix version inside the render copy.
  public static var marker: String { "<meta name=\"note-sandbox\" content=\"\(version)\">" }

  /// Only for printing and the paged PDF (the working copy for writing, PDF export):
  /// a diagram, picture, table or code block that would straddle a page break starts
  /// on the next page instead of being cut in two, and so does a heading of several lines.
  /// A heading can still stay alone at the bottom of a page: WebKit ignores
  /// `break-after:avoid`. Element selectors only, so a note's own print rules (classes,
  /// ids) win.
  ///
  /// In Turkish and Azerbaijani the system font draws "i" with a glyph of its own that a
  /// PDF does not name: "bir" came out as "b!r" when searched or copied. With the script
  /// named as Cyrillic the font uses the plain "i", which looks the same, and the language
  /// still counts for capitals: "istanbul" becomes "İSTANBUL". `-webkit-locale:auto` did
  /// both on iOS 26, on iOS 27 it gives "ISTANBUL" (runs 51417845150 and 51942033815).
  ///
  /// In Bulgarian the font has shapes of its own for many Cyrillic letters, and the whole
  /// text came out as signs. In Serbian it is one letter, "\u{431}". A PDF shows the general
  /// shapes instead and can be read back.
  public static let printRule =
    "<style media=\"print\">svg,img,canvas,video,figure,table,pre,blockquote,"
    + "h1,h2,h3,h4,h5,h6{break-inside:avoid}"
    + ":lang(tr){-webkit-locale:\"tr-Cyrl\"}:lang(az){-webkit-locale:\"az-Cyrl\"}"
    + ":lang(bg),:lang(sr){-webkit-locale:auto}</style>"

  /// Whether a render copy was made by this version. `head` is the start of the file;
  /// the prefix sits within the first few hundred bytes.
  public static func isCurrent(head: String) -> Bool {
    head.contains(marker)
  }

  public static func prepare(_ html: String, policy: SandboxPolicy = .offline) -> String {
    let source = OfflineLibrary.localize(html.withoutByteOrderMark)

    var prefix = "<meta charset=\"utf-8\">" + marker
    prefix += "<meta http-equiv=\"Content-Security-Policy\" "
    prefix += "content=\"\(policy.contentSecurityPolicy)\">"
    prefix += "<meta name=\"referrer\" content=\"no-referrer\">"
    if !DocumentInspector.hasViewport(source) {
      prefix += "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
    }
    prefix += printRule

    // Without a DOCTYPE the page is in quirks mode anyway; the prefix goes first.
    let split = source.withHTMLBytes { html -> Int in
      let open = html.afterSpaces(from: 0)
      guard html.has("<!doctype", at: open) else { return 0 }
      return html.next(UInt8(ascii: ">"), from: open).map { $0 + 1 } ?? 0
    }
    let index = source.utf8.index(source.startIndex, offsetBy: split)
    var render = ""
    render.reserveCapacity(source.utf8.count + prefix.utf8.count)
    render += source[..<index]
    render += prefix
    render += source[index...]
    return render
  }
}
