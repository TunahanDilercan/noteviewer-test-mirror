"""Builds the heart note in many languages: python -I -X utf8 samples/heart/build_all.py FOLDER [LANGUAGE...]
Without languages: all of texts/. The turning pictures come from the finished note in samples/showcase."""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import build, texts
out = pathlib.Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
frames = build.frames_of(texts.HERE.parent / 'showcase' / '11-kalp-3b.html')
languages = sys.argv[2:] or sorted(f.stem for f in (texts.HERE / 'texts').glob('*.txt'))
for language in languages:
    (out / f'{language}.html').write_text(build.note(frames, language), encoding='utf-8', newline='\n')
    (out / f'{language}.title.txt').write_text(texts.load(language)['title'], encoding='utf-8')
    (out / f'{language}.library.txt').write_text(texts.library(language), encoding='utf-8', newline='\n')
print(len(languages), 'heart notes in', out)
