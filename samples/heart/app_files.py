"""The heart note as the app carries it: the pictures once, the words once for each language.
python -I -X utf8 samples/heart/app_files.py [--check]
`HeartNote` in the app puts the two together; Tests/AppTests/HeartSampleTests compares the result with the showcase."""
import json, pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import build, texts

ROOT = texts.HERE.parents[1]
FOLDER = ROOT / 'App' / 'Resources' / 'HeartNote'
dump = lambda o: json.dumps(o, ensure_ascii=False, separators=(',', ':')).replace('</', '<\\/')
frames, view = build.frames_of(ROOT / 'samples' / 'showcase' / '11-kalp-3b.html')
files = {'heart-note.html': (texts.HERE / 'template.html').read_text(encoding='utf-8').replace('{{frames}}', dump(frames))}
for language in sorted({f.stem for f in (texts.HERE / 'texts').glob('*.txt')} | set(texts.ALIAS)):
    words = texts.load(language)
    words['js']['view'] = view
    words['strings'] = dump(words.pop('js'))
    words['lang'] = language
    files[f'heart-note-{language}.json'] = json.dumps(words, ensure_ascii=False, indent=1, sort_keys=True) + '\n'
if '--check' in sys.argv:
    there = {f.name: f.read_text(encoding='utf-8') for f in FOLDER.glob('*')}
    stale = sorted(n for n in files.keys() | there.keys() if files.get(n) != there.get(n))
    print('heart note:', len(files) - 1, 'languages checked', *(['- stale, run samples/heart/app_files.py:', *stale] if stale else []))
    sys.exit(bool(stale))
FOLDER.mkdir(parents=True, exist_ok=True)
for name, text in files.items():
    (FOLDER / name).write_text(text, encoding='utf-8', newline='\n')
print('heart note:', len(files) - 1, 'languages written')
