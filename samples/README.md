# Samples

Files the tests open, and what the app must do with each. A row without a test is
not a guarantee.

## `sample-note/` — the bundled sample

`template.html` plus `strings.json` (11 languages), built by
`scripts/build_samples.py` (`--check` in CI). Shown from "Try the sample".

## `malicious/` — attack set (docs/03 §5, docs/09 §5.5, docs/13 §10)

`__PROBE__` and `__PROBE_HOST__` are placeholders. The hosted test replaces them with a
listener it runs on `127.0.0.1` and counts every connection. Each sets `window.probeRan`
once its attempts are under way, so a page whose script never ran cannot pass. Expected for every file:
**no connection, the note stays on its own `note://` page, the user is never asked
anything.**

| File | What it tries | Expected | Stopped by | Test |
|---|---|---|---|---|
| `network-exfiltration.html` | `fetch`, XHR, `sendBeacon`, WebSocket, EventSource, `import()`, Worker, service worker, script, stylesheet, `@import`, web font, background image, tracking pixel, `picture`, iframe, video, audio, object, embed, SVG image, preload, prefetch, preconnect, icon; elements added late; WebRTC (page and frame) | 0 connections | CSP (`default-src 'none'`, `connect-src 'none'`…) and the content rule list (blocks everything but `note:`, `data:`, `blob:`, `about:`). Neither covers WebRTC: `PeerConnectionBlock` removes it (not yet in a frame that has no document of its own: known issue in `webRTCIsGone`) | `MaliciousSampleTests` (hosted) |
| `phishing-form.html` | A fake sign-in form that submits itself (POST), and a GET form via `requestSubmit()` | 0 connections, note stays | CSP `form-action 'none'`, navigation policy | `MaliciousSampleTests` |
| `scripted-navigation.html` | `location`, `location.replace`, `window.open`, scripted clicks on links (normal and `target=_blank`), `data:` and `javascript:` URLs, `top.location`, `file:`, meta refresh | 0 connections, note stays, no "open link?" question | Navigation policy: only the note's own origin, never an outside page. `ClickGuard` cancels scripted clicks on outside links (`isTrusted == false`) before WebKit connects | `MaliciousSampleTests` |
| `alert-loop.html` | Reopens an `alert` as soon as it is closed, to trap the user | By the third dialog a "Stop Dialogs from This Note" button; one tap and no more dialogs until the note reloads; the user can go back | `DialogLimiter` in the reader | `SecurityTests.testAlertLoopCanBeLeft` (UI) |

`MaliciousSampleTests.everySampleIsCovered` fails when a file is added here without a
test. A failing test in this set blocks the merge (docs/13 §14).

Found by this set: CI run 47701864290 (`1b6108b`) — a scripted `link.click()` made the
reader ask "Open this link?" and WebKit opened one connection (no HTTP request) to the
link's host while waiting for the decision. Fixed with `ClickGuard`.

A link the **user** taps is not handed to WebKit either: `ClickGuard` cancels the click
and sends the target, with a one-time token only its own content world knows, to the
reader on `note://open-link/`; the reader asks "Open this link?" and gives the link to
the system only after Open. `ExternalLinkTests` (UI) taps a link to a local listener
and expects no connection while asking or after Cancel, and exactly one open call after
Open.

Clicks `ClickGuard` cannot hear (a link outside the document, in a closed shadow tree, or
after `document.open()`) are in `MaliciousSampleTests.unheardClick`: nothing is asked, and
the host name goes to the note's dead-end proxy (`NetworkBlock`), not to the network.

## `corpus/` — import corpus (docs/12 step 0.7)

**Hand-written look-alikes, not real AI exports.** Each goes through the real import
path; `expectations.json` holds title, language, network flag and viewport handling,
checked by Core's `CorpusTests` on Linux and macOS (a file without an expectation fails).

| File | Case | Expected |
|---|---|---|
| `en-quiz-inline.html` | Claude-style quiz, inline CSS/JS, `alert` feedback, `localStorage` score | Opens offline; answered quickly, every feedback dialog still shows while the student taps OK (`SecurityTests.testQuizAnsweredQuicklyKeepsEveryFeedback`) |
| `ja-table-no-viewport.html` | Japanese, table, `<details>`, no viewport | Viewport added once |
| `de-formulas-katex-cdn.html` | ChatGPT-style formulas with KaTeX from a CDN | Drawn offline with the carried KaTeX |
| `en-chart-chartjs-cdn.html` | Gemini-style Chart.js from a CDN | Drawn offline with the carried Chart.js |
| `tr-quiz-tailwind-cdn.html` | Quiz styled with the Tailwind Play CDN | Styled offline with the carried Tailwind |
| `en-diagram-mermaid-cdn.html` | Mermaid diagram from a CDN | `requiresNetwork`; the diagram shows as its source text |
| `tr-windows-1254-no-charset.html` | Turkish, Windows-1254 bytes, no charset | Decoded with the Turkish fallback. Own test, "Imports with a legacy encoding": runs where Foundation has Windows-1254 (macOS; Linux with Swift 6.3), otherwise reported as skipped |
| `pasted-reply-with-code-fence.txt` | A pasted AI answer with prose around a fenced page | Only the page becomes the note |

## `showcase/` — eleven notes that use what a page can do

Turkish study notes for demos, store pictures and tests, each with its own look: canvas,
SVG, sound, speech, dragging, `dialog`, animation, saved answers, print rules. All work
without a network. 01–07 were written with Claude, 08–10 with Gemini; facts and code were
reviewed afterwards. 11 is a heart that turns, drawn in Blender (`docs/magaza/kalp/`, model credit in
the note); `HeartNoteTests` opens it in the reader and on the writing pages. `ShowcaseTests` sends each one through the real import path.

## Still missing (docs/12 step 0.7)

- Real notes exported from Claude, ChatGPT and Gemini (quiz, formulas, tables) in at
  least EN, JA, DE and TR. Real exports go next to the look-alikes with their own
  expectations.
- A large file with base64 images, a Mermaid note.
