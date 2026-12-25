"""One heart note: python -I -X utf8 samples/heart/build.py FRAMES.json|NOTE.html LANGUAGE OUT.html
A finished note can stand in for the frames, so a new text needs neither Blender nor Pillow."""
import base64, io, json, pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from texts import HERE, load

INSIDE = {'tricuspid', 'mitral', 'aorticValve', 'pulmonaryValve', 'papillaryLeft', 'papillaryRight', 'septum', 'leftVentricle', 'rightAtrium', 'rightVentricle'}

def best_views(frames):
    """The view each part is shown in: where most of it is seen, the front view preferred when it shows nearly as much."""
    from PIL import Image
    seen = {}
    for kind in ('dis', 'ic'):
        for angle, (_, part_map) in frames[kind]['kare'].items():
            h = Image.open(io.BytesIO(base64.b64decode(part_map.split(',')[1]))).convert('L').histogram()
            for n, part in enumerate(frames[kind]['parca']):
                seen.setdefault(part, {})[(kind, int(angle))] = h[(n + 1) * 10] * (2.2 if angle == '0' else 1)
    view = {}
    for part, c in seen.items():
        c = {q: s for q, s in c.items() if (q[0] == 'ic') == (part in INSIDE)} or c
        view[part] = list(max(c, key=c.get))
    return view

def frames_of(path):
    """(frames, views) from frames.py's JSON or out of a finished note."""
    raw = pathlib.Path(path).read_text(encoding='utf-8')
    if str(path).endswith('.html'):
        return json.loads(re.search(r'const KARE = (\{.*\});', raw).group(1)), json.loads(re.search(r'const T = (\{.*\});', raw).group(1))['view']
    frames = json.loads(raw)
    px = lambda points: [[round(x / frames['en'], 4), round((y - 60) / frames['boy'], 4), a] for x, y, a in points]
    frames.update(sayi=36, sinir=7, yolRenk=['#3f86ff', '#ff3b30'], yol=[
        px([(240,112,1),(240,215,1),(222,320,1),(222,420,1),(275,470,1),(350,530,1),(395,490,1),(372,405,1),(366,330,1),(392,262,1),(415,215,1)]),
        px([(507,258,1),(466,288,1),(455,350,.35),(462,430,1),(515,515,1),(500,430,1),(440,372,.25),(370,345,.25),(322,290,1),(312,215,1),(335,135,1),(385,100,1)])])
    return frames, best_views(frames)

def note(source, language):
    frames, view = source
    text = load(language); page = (HERE / 'template.html').read_text(encoding='utf-8')
    text['js']['view'] = view
    for key, value in text.items():
        if key != 'js': page = page.replace('{{%s}}' % key, value)
    dump = lambda o: json.dumps(o, ensure_ascii=False, separators=(',', ':')).replace('</', '<\\/')
    page = page.replace('{{strings}}', dump(text['js'])).replace('{{frames}}', dump(frames))
    assert '{{' not in page, page[page.index('{{'):][:60]
    return page

if __name__ == '__main__':
    source, language, out = sys.argv[1:4]
    page = note(frames_of(source), language)
    pathlib.Path(out).write_text(page, encoding='utf-8', newline='\n'); print(len(page.encode()) // 1024, 'KB')
