import WebKit

extension WKWebView {
  /// Gets a note's colours ready for paper. Print leaves backgrounds out to save ink, and
  /// with them go boxes, highlights, the colour of a chosen answer and bars drawn in CSS:
  /// a light note keeps all of them.
  ///
  /// A note designed dark becomes dark words on white paper, which is what a pen needs.
  /// WebKit alone would print its white words in light gray (#ABABAB). Coloured words stay
  /// in a darker shade of their colour, drawings stay on the background they were made for.
  /// A note that only follows the dark mode of the device is always light on paper.
  ///
  /// Call it when the page has settled, and again for every new PDF: answers change colours.
  func keepsColoursOnPaper() async {
    _ = await finishes(PaperColours.script, within: .seconds(1))
  }
}

enum PaperColours {
  /// The style sheet is not an element, so the note's scripts are not told of a change.
  static let script = """
    const root = document.documentElement;
    const sheet = globalThis.paperSheet ??= new CSSStyleSheet();
    if (!document.adoptedStyleSheets.includes(sheet)) {
      document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
    }
    sheet.replaceSync('');

    // Painted, because a colour can be written as rgb(), oklch() and more.
    const context = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
    const painted = new Map();
    const paint = colour => {
      if (!painted.has(colour)) {
        context.clearRect(0, 0, 1, 1);
        context.fillStyle = colour;
        context.fillRect(0, 0, 1, 1);
        painted.set(colour, Array.from(context.getImageData(0, 0, 1, 1).data));
      }
      return painted.get(colour);
    };
    const brightness = ([red, green, blue]) => (red * 299 + green * 587 + blue * 114) / 1000;

    // What most of the words look like, not the body alone: many notes set their colours on
    // a box around everything.
    const words = [];
    let lightLetters = 0;
    let darkLetters = 0;
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let count = 0; count < 4000 && walker.nextNode(); count++) {
      const letters = walker.currentNode.data.trim().length;
      const element = walker.currentNode.parentElement;
      if (letters === 0 || element.closest('script, style, noscript, svg')) continue;
      if (element.getClientRects().length === 0) continue;
      const colour = paint(getComputedStyle(element).color);
      if (colour[3] < 30) continue;
      words.push([element, colour]);
      if (brightness(colour) > 150) lightLetters += letters; else darkLetters += letters;
    }

    const followsDevice = matchMedia('(prefers-color-scheme: dark)').matches
      && (document.querySelector('meta[name="color-scheme"][content*="light"]') !== null
        || Array.from(document.querySelectorAll('style'), style => style.textContent)
          .some(css => /prefers-color-scheme|color-scheme:[^;}]*light/.test(css)));
    if (lightLetters <= darkLetters || followsDevice) {
      // `:where` lets the note's own rule win.
      sheet.replaceSync(`@media print { :where(:root) {
        -webkit-print-color-adjust: exact; print-color-adjust: exact } }`);
      return true;
    }
    // The note asks for its dark page on paper too.
    if (getComputedStyle(root).getPropertyValue('print-color-adjust') === 'exact') return true;

    const pathTo = element => element === root ? ':root' : pathTo(element.parentElement)
      + `>:nth-child(${Array.prototype.indexOf.call(element.parentElement.children, element) + 1})`;
    const backdrop = element => {
      for (let box = element; box !== null; box = box.parentElement) {
        const colour = getComputedStyle(box).backgroundColor;
        if (paint(colour)[3] > 200) return colour;
      }
      return '#1c1c1e';
    };
    const rules = [`:not(svg, svg *), ::before, ::after { color: #1c1c1e !important;
      background: none !important;
      -webkit-text-fill-color: currentcolor !important; text-shadow: none !important }`];
    for (const [element, [red, green, blue]] of words) {
      if (Math.max(red, green, blue) - Math.min(red, green, blue) < 60) continue;
      const shade = Math.min(1, 95 / brightness([red, green, blue]));
      const [r, g, b] = [red, green, blue].map(part => Math.round(part * shade));
      rules.push(`${pathTo(element)} { color: rgb(${r}, ${g}, ${b}) !important }`);
    }
    for (const drawing of Array.from(document.querySelectorAll('svg, canvas')).slice(0, 300)) {
      if (drawing.parentElement.closest('svg') !== null) continue;
      rules.push(`${pathTo(drawing)} { color: ${getComputedStyle(drawing).color};
        background-color: ${backdrop(drawing)} !important;
        -webkit-print-color-adjust: exact; print-color-adjust: exact }`);
    }
    sheet.replaceSync(`@media print { ${rules.join(' ')} }`);
    return true;
    """
}
