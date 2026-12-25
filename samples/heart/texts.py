"""One text file per language: texts/<language>.txt, 70 lines in a fixed order. `python -I -X utf8 texts.py` checks all."""
import pathlib, sys
HERE = pathlib.Path(__file__).parent
sys.path.insert(0, str(HERE.parents[1] / 'scripts'))
from alphabets import mixed_words
UI = 'title hint stageLabel canvasLabel cut names flow startQuiz showMe listTitle turnLeft turnRight pathTitle pathText trapTitle trapText disclaimer credit'.split()
PARTS = [('rightAtrium', 'Atrium dextrum'), ('tricuspid', 'Valva tricuspidalis'), ('rightVentricle', 'Ventriculus dexter'), ('pulmonaryValve', 'Valva trunci pulmonalis'),
         ('pulmonaryTrunk', 'Truncus pulmonalis'), ('pulmonaryVeins', 'Venae pulmonales'), ('leftAtrium', 'Atrium sinistrum'), ('mitral', 'Valva mitralis'),
         ('leftVentricle', 'Ventriculus sinister'), ('aorticValve', 'Valva aortae'), ('aorta', 'Aorta'), ('septum', 'Septum interventriculare'),
         ('papillaryRight', 'Musculi papillares'), ('papillaryLeft', 'Musculi papillares'), ('superiorVenaCava', 'Vena cava superior'), ('inferiorVenaCava', 'Vena cava inferior'),
         ('coronaryArteries', 'Arteriae coronariae'), ('cardiacVeins', 'Venae cordis')]
PATH = ['superiorVenaCava', 'rightAtrium', 'tricuspid', 'rightVentricle', 'pulmonaryTrunk', 'pulmonaryVeins', 'leftAtrium', 'mitral', 'leftVentricle', 'aorta']
QUIZ = [(['leftVentricle'], 'ic'), (['tricuspid'], 'ic'), (['pulmonaryTrunk'], 'dis'), (['coronaryArteries'], 'dis'), (['septum'], 'ic'), (['leftAtrium'], 'dis'),
        (['papillaryRight', 'papillaryLeft'], 'ic'), (['aorta'], 'dis')]
JS = 'lowOxygen highOxygen tapHint right wrong answer here next finish score perfect tryAgain welcome welcomeText'.split()
MODEL = 'BodyParts3D, © The Database Center for Life Science, CC Attribution 4.0 International'

ALIAS = {'es-419': 'es', 'fr-CA': 'fr'}  # the same words serve both

def load(lang):
    lines = [l.strip() for l in (HERE / 'texts' / f'{ALIAS.get(lang, lang)}.txt').read_text(encoding='utf-8').splitlines() if l.strip()]
    assert len(lines) == 70, f'{lang}: {len(lines)} lines'
    it = iter(lines)
    def pair():
        line = next(it); p = [x.strip() for x in line.split('|')]
        assert len(p) == 2 and all(p), f'{lang}: {line[:60]}'
        return p
    note = {k: next(it) for k in UI}
    note['credit'] = note['credit'].replace('{model}', MODEL)
    short = next(it)
    parts = {k: [n, latin, t] for (k, latin) in PARTS for n, t in [pair()]}
    path = [[k, 'blue' if i < 5 else 'red', next(it)] for i, k in enumerate(PATH)]
    quiz = [[q, a, view, 0, '', why] for a, view in QUIZ for q, why in [pair()]]
    quiz[5][4] = next(it)
    js = {k: next(it) for k in JS}
    js.update(short={'papillaryLeft': short}, parts=parts, path=path, quiz=quiz, startQuiz=note['startQuiz'], keepCapitals=lang == 'de')
    note.update(lang=lang, dir='rtl' if lang in ('ar', 'he', 'fa', 'ur') else 'ltr', js=js)
    assert MODEL in note['credit'], f'{lang}: credit'
    assert js['wrong'].count('%@') == js['answer'].count('%@') == 1 and '%1' in js['score'] and '%2' in js['score'], f'{lang}: placeholders'
    assert not any('|' in l for l in list(note[k] for k in UI) + [short]), f'{lang}: stray bar'
    names = [p[0] for p in parts.values()]
    assert len(set(names)) == 18, f'{lang}: two parts share a name'
    return note

def library(lang):
    """The other notes in the pictures of the library, one a line as "title|folder" (`-UITestSeedNotes`)."""
    rows = {r[0].strip(): r[1:] for r in (l.split('|') for l in (HERE / 'library.txt').read_text(encoding='utf-8').splitlines() if l and l[0] != '#')}
    notes = [[x.strip() for x in n.split(' / ')] for n in rows[ALIAS.get(lang, lang)]]
    assert len(notes) == 5 and all(len(n) == 2 and all(n) for n in notes), f'{lang}: library.txt'
    return '\n'.join('|'.join(n) for n in notes)

if __name__ == '__main__':
    english = load('en'); bad = 0
    for f in sorted((HERE / 'texts').glob('*.txt')):
        try:
            n = load(f.stem)
            wrong = mixed_words(f.read_text(encoding='utf-8') + library(f.stem)); assert not wrong, f'{f.stem}: two alphabets in {wrong}'
        except (AssertionError, KeyError) as e: print('ERROR', e); bad += 1; continue
        same = [k for k in UI[:-1] + JS if f.stem != 'en' and (n.get(k) or n['js'][k]) == (english.get(k) or english['js'][k])]
        long = [p[0] for p in n['js']['parts'].values() if len(p[0]) > 34]
        print(f.stem, 'ok', *(['same as English:', *same] if same else []), *(['long names:', *long] if long else []))
    sys.exit(bad > 0)
