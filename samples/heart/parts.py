import csv, zipfile, json, sys
src, table, out = sys.argv[1:4]
d={}
for r in csv.reader(open(table,encoding='utf-8'),delimiter='\t'):
    if len(r)>2: d.setdefault(r[1],[]).append(r[2])
g=lambda *n: sorted({f for k in n for f in d.get(k,[])})
minus=lambda a,*n: sorted(set(a)-set(g(*n)))
parts={
 'rightAtrium':g('wall of right atrium'),'leftAtrium':g('wall of left atrium'),
 'rightVentricle':minus(g('wall of right ventricle'),'papillary muscle of right ventricle'),
 'leftVentricle':minus(g('wall of left ventricle'),'papillary muscle of left ventricle'),
 'papillaryRight':g('papillary muscle of right ventricle'),'papillaryLeft':g('papillary muscle of left ventricle'),
 'tricuspid':g('tricuspid valve'),
 'mitral':g('anterior leaflet of mitral valve','posterior leaflet of mitral valve'),
 'aorticValve':g('aortic valve'),'pulmonaryValve':g('pulmonary valve'),
 'aorta':g('ascending aorta','arch of aorta'),'superiorVenaCava':g('superior vena cava'),'inferiorVenaCava':g('inferior vena cava'),
 'pulmonaryTrunk':g('pulmonary trunk'),
 'pulmonaryArteries':minus(g('right pulmonary artery','left pulmonary artery'),'intrapulmonary part of right pulmonary artery','intrapulmonary part of left pulmonary artery'),
 'pulmonaryVeins':[f for s in('right superior','right inferior','left superior','left inferior') for f in minus(g(s+' pulmonary vein'),'intrapulmonary part of '+s+' pulmonary vein')],
 'coronaryArteries':g('right coronary artery','left coronary artery'),
 'cardiacVeins':g('coronary sinus tree'),
 'cavityRA':g('cavity of right atrium'),'cavityLA':g('cavity of left atrium'),'cavityRV':g('cavity of right ventricle'),'cavityLV':g('cavity of left ventricle'),
}
z=zipfile.ZipFile(src); names={n.rsplit('/',1)[-1][:-4]:n for n in z.namelist() if n.endswith('.obj')}
import os
os.makedirs(out,exist_ok=True)
used=set()
for k,fs in parts.items():
    lo=[1e9]*3; hi=[-1e9]*3; nf=0
    for f in fs:
        if f not in names: print('  missing',k,f); continue
        data=z.read(names[f]).decode('utf-8','replace'); open(f'{out}/{f}.obj','w').write(data)
        for l in data.splitlines():
            if l.startswith('v '):
                p=list(map(float,l.split()[1:4])); lo=[min(a,b) for a,b in zip(lo,p)]; hi=[max(a,b) for a,b in zip(hi,p)]
            elif l.startswith('f '): nf+=1
    print(f'{k:18} files {len(fs):3} faces {nf:6}', [round(x) for x in lo],[round(x) for x in hi], 'dup' if used&set(fs) else '')
    used|=set(fs)
json.dump(parts,open(f'{out}/parts.json','w'))
