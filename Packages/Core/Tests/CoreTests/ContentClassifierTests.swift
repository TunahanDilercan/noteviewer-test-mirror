import Testing

@testable import Core

@Suite("ContentClassifier and HTMLEntities")
struct ContentClassifierTests {
  @Test(
    "Classifies incoming text",
    arguments: [
      (Fixtures.quizSite, ContentKind.htmlDocument),
      ("Here you go:\n```html\n<!DOCTYPE html><p>x</p></html>\n```", .htmlDocument),
      (
        "import React, { useState } from 'react';\nexport default function Quiz() {\n"
          + "  return (<div className=\"q\">Hi</div>);\n}", .jsxSource
      ),
      ("<div><h2>Başlık</h2><p>Metin</p></div>", .htmlFragment),
      ("# Başlık\n\nMetin", .markdown),
      ("- bir\n- iki\n", .markdown),
      ("Sadece metin.", .plainText),
      ("  \n ", .empty),
    ]
  )
  func classify(text: String, expected: ContentKind) {
    #expect(ContentClassifier.classify(text) == expected)
  }

  @Test("Decodes numeric and named references; leaves unknown ones")
  func entities() {
    #expect(HTMLEntities.decode("&lt;b&gt; &amp; &#39;x&#39;") == "<b> & 'x'")
    #expect(HTMLEntities.decode("&#x1F600;&#8594;") == "😀→")
    #expect(HTMLEntities.decode("&foo; & plain") == "&foo; & plain")
    #expect(HTMLEntities.decode("no refs") == "no refs")
  }
}
