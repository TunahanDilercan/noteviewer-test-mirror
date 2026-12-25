# python -I frames.py FRAMES_DIR OUT.json SIZE QUALITY : crops all angles to one box and packs pictures and part maps
import sys, io, json, base64, glob, re, os
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
src, out, size, q = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
rgb = sorted(glob.glob(src + '/f[13]-rgb-*.png'))
def box(f): return Image.open(f).getchannel('A').point(lambda a: 255 if a > 8 else 0).getbbox()
with ThreadPoolExecutor(6) as ex: bs = list(ex.map(box, rgb))
W = Image.open(rgb[0]).width; pad = 6
b = [max(0, min(x[0] for x in bs) - pad), max(0, min(x[1] for x in bs) - pad), min(W, max(x[2] for x in bs) + pad), min(W, max(x[3] for x in bs) + pad)]
bw, bh = b[2] - b[0], b[3] - b[1]; k = size / bw
def pack(f):
    i = Image.open(f).crop(b); i = i.resize((size, round(bh * k)), Image.LANCZOS) if k != 1 else i
    o = io.BytesIO(); i.save(o, 'WEBP', quality=q, method=4, alpha_quality=80)
    m = Image.open(f.replace('-rgb-', '-id-')).convert('RGBA'); s = m.width / W
    m = m.crop([round(v * s) for v in b]); r, a = m.getchannel('R'), m.getchannel('A')
    v = Image.composite(r.point(lambda p: round(p / 10)), Image.new('L', m.size, 0), a.point(lambda p: 255 if p > 127 else 0))
    p = Image.new('P', m.size); p.putdata(list(v.tobytes())); p.putpalette([c for n in range(26) for c in (n * 10,) * 3]); e = io.BytesIO(); p.save(e, 'PNG', optimize=True)
    return f, o.getvalue(), e.getvalue()
with ThreadPoolExecutor(6) as ex: res = list(ex.map(pack, rgb))
d = {'dis': {}, 'ic': {}}; n1 = n2 = 0
for f, a, m in res:
    kind, i = re.search(r'f([13])-rgb-(\d+)', f).groups(); n1 += len(a); n2 += len(m)
    d['dis' if kind == '1' else 'ic'][int(i)] = ['data:image/webp;base64,' + base64.b64encode(a).decode(), 'data:image/png;base64,' + base64.b64encode(m).decode()]
parts = {k: re.search(r'PARTS (\S+)', open(f'{src}/r{n}.log').read()).group(1).split(',') for k, n in (('dis', 1), ('ic', 3))}
json.dump({'en': bw, 'boy': bh, 'dis': {'parca': parts['dis'], 'kare': d['dis']}, 'ic': {'parca': parts['ic'], 'kare': d['ic']}}, open(out, 'w'))
print('box', b, 'pictures', n1 // 1024, 'KB maps', n2 // 1024, 'KB; file part', os.path.getsize(out) // 1024, 'KB')
