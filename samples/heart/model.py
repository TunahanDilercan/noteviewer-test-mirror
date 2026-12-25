# blender -b --factory-startup -P heart.py -- OBJ OUT MODE(outside|cut) SIZE SAMPLES ANGLE
import bpy, bmesh, json, math, sys, time
from mathutils import Vector, Matrix
obj, out, mode, size, samples, septum, plane, plane2 = sys.argv[sys.argv.index('--')+1:]
plane, plane2 = ([float(v) for v in q.split(',')] for q in (plane, plane2))
size, samples, angle = int(size), int(samples), septum
bpy.ops.wm.read_factory_settings(use_empty=True)
parts = json.load(open(f'{obj}/parts.json'))
CENTER = Vector((20, -122, 1232)); K = 0.02
def load(name, files):
    verts, faces = [], []
    for f in files:
        base = len(verts)
        for l in open(f'{obj}/{f}.obj'):
            if l.startswith('v '): verts.append((Vector(map(float, l.split()[1:4])) - CENTER) * K)
            elif l.startswith('f '): faces.append([int(p.split('/')[0]) - 1 + base for p in l.split()[1:]])
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], faces); me.validate()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o); return o
def mod(o, kind, **kw):
    m = o.modifiers.new(kind, kind)
    for k, v in kw.items(): setattr(m, k, v)
    bpy.context.view_layer.objects.active = o; bpy.ops.object.modifier_apply(modifier=m.name)
def mat(name, color, rough=.38, sss=.12, coat=.35):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*color, 1); b.inputs['Roughness'].default_value = rough
    b.inputs['Subsurface Weight'].default_value = sss; b.inputs['Subsurface Radius'].default_value = (.12, .04, .02)
    b.inputs['Coat Weight'].default_value = coat; b.inputs['Coat Roughness'].default_value = .2
    if name in ('muscle', 'muscle2', 'atriumR', 'atriumL', 'papillary', 'cutface'):
        # muscle fibres: noise drawn out along one direction, as colour and as relief
        N, L = m.node_tree.nodes, m.node_tree.links
        co, mp, no, bu = N.new('ShaderNodeTexCoord'), N.new('ShaderNodeMapping'), N.new('ShaderNodeTexNoise'), N.new('ShaderNodeBump')
        mp.inputs['Rotation'].default_value = (.3, .9, .5); mp.inputs['Scale'].default_value = (3, 3, 26) if name != 'cutface' else (14, 14, 14)
        no.inputs['Scale'].default_value = 1.6; no.inputs['Detail'].default_value = 6; bu.inputs['Strength'].default_value = .12; bu.inputs['Distance'].default_value = .05
        mx = N.new('ShaderNodeMix'); mx.data_type = 'RGBA'; mx.inputs[6].default_value = (*[c * .8 for c in color], 1); mx.inputs[7].default_value = (*[min(1, c * 1.12) for c in color], 1)
        L.new(co.outputs['Object'], mp.inputs['Vector']); L.new(mp.outputs['Vector'], no.inputs['Vector']); L.new(no.outputs[0], bu.inputs['Height'])
        L.new(bu.outputs['Normal'], b.inputs['Normal']); L.new(no.outputs[0], mx.inputs[0]); L.new(mx.outputs[2], b.inputs['Base Color'])
    return m
def grown(name, files, mm):
    o = load(name, files); mod(o, 'REMESH', mode='VOXEL', voxel_size=.03)
    mod(o, 'SMOOTH', factor=.5, iterations=12)
    # in small steps, remeshed between them, so the surface does not fold over itself
    n = max(1, round(mm / 2))
    for _ in range(n):
        mod(o, 'DISPLACE', strength=mm / n * K, mid_level=0); mod(o, 'REMESH', mode='VOXEL', voxel_size=.03)
        mod(o, 'SMOOTH', factor=.5, iterations=3)
    return o
def cutout(o, tool, op='DIFFERENCE'): mod(o, 'BOOLEAN', object=tool, operation=op, solver='EXACT', material_mode='TRANSFER')
def paint(o, m):
    o.data.materials.clear(); o.data.materials.append(M[m])
    for f in o.data.polygons: f.material_index = 0
RED, DEEP, BLUE, CREAM = (.62, .055, .05), (.42, .03, .035), (.06, .14, .42), (.86, .66, .5)
M = {'muscle': mat('muscle', (.50, .075, .06)), 'muscle2': mat('muscle2', (.56, .11, .08)), 'atriumR': mat('atriumR', (.46, .13, .15)), 'atriumL': mat('atriumL', (.60, .16, .13)),
     'artery': mat('artery', RED), 'vein': mat('vein', BLUE), 'valve': mat('valve', CREAM, .45, .2), 'papillary': mat('papillary', (.66, .2, .15)),
     'cutface': mat('cutface', (.70, .17, .13), .5, .15, .15)}
t = time.time()
cavLV, cavRV = load('cavLV', parts['cavityLV']), load('cavRV', parts['cavityRV'])
for c in (cavLV, cavRV): mod(c, 'REMESH', mode='VOXEL', voxel_size=.02); mod(c, 'SMOOTH', factor=.5, iterations=4)
LV, RV = grown('leftVentricle', parts['cavityLV'], 9.5), grown('rightVentricle', parts['cavityRV'] + parts['pulmonaryValve'], 3)
cavPV = grown('cavPV', parts['pulmonaryValve'], 1)
cavLA, cavRA = load('cavLA', parts['cavityLA']), load('cavRA', parts['cavityRA'])
for c in (cavLA, cavRA): mod(c, 'REMESH', mode='VOXEL', voxel_size=.02)
LVsolid = LV.copy(); LVsolid.data = LV.data.copy(); bpy.context.collection.objects.link(LVsolid)
for c in (cavLV, cavRV, cavLA, cavRA): cutout(LV, c)
for c in (cavRV, cavRA, cavLA, cavPV): cutout(RV, c)
# Only the right one: this step would fill the closed hollow of the left one again.
mod(RV, 'REMESH', mode='VOXEL', voxel_size=.022)
cutout(RV, LVsolid); bpy.data.objects.remove(LVsolid)
paint(LV, 'muscle'); paint(RV, 'muscle2')
shown = {'leftVentricle': LV, 'rightVentricle': RV}
if mode == 'cut':
    # The wall between the ventricles is cut with the right one: without it they would look joined.
    zone = grown('zone', parts['cavityRV'], float(septum)); wall = LV.copy(); wall.data = LV.data.copy(); wall.name = 'septum'
    bpy.context.collection.objects.link(wall); cutout(wall, zone, 'INTERSECT'); cutout(LV, zone); bpy.data.objects.remove(zone)
    paint(wall, 'muscle'); paint(LV, 'muscle'); shown['septum'] = wall
look = {'rightAtrium': 'atriumR', 'leftAtrium': 'atriumL', 'papillaryRight': 'papillary', 'papillaryLeft': 'papillary', 'tricuspid': 'valve', 'mitral': 'valve',
        'aorticValve': 'valve', 'pulmonaryValve': 'valve', 'aorta': 'artery', 'superiorVenaCava': 'vein', 'inferiorVenaCava': 'vein', 'pulmonaryTrunk': 'vein',
        'pulmonaryVeins': 'artery', 'coronaryArteries': 'artery', 'cardiacVeins': 'vein'}
for k, m in look.items():
    o = load(k, parts[k] + (parts['pulmonaryArteries'] if k == 'pulmonaryTrunk' else []))
    if k in ('aorta', 'pulmonaryTrunk', 'pulmonaryArteries', 'pulmonaryVeins', 'superiorVenaCava', 'inferiorVenaCava'):
        mod(o, 'REMESH', mode='VOXEL', voxel_size=.02); mod(o, 'SMOOTH', factor=.5, iterations=8)
        if k in ('aorta', 'pulmonaryTrunk') and mode == 'cut':
            inner = o.copy(); inner.data = o.data.copy(); bpy.context.collection.objects.link(inner)
            mod(inner, 'DISPLACE', strength=-1.8 * K, mid_level=0); mod(inner, 'REMESH', mode='VOXEL', voxel_size=.02)
            cutout(o, inner); bpy.data.objects.remove(inner)
    paint(o, m); shown[k] = o
for c in (cavLV, cavRV, cavLA, cavRA, cavPV): bpy.data.objects.remove(c)
low = (1150 - CENTER.z) * K   # the long lower vena cava ends below the heart
bpy.ops.mesh.primitive_cube_add(size=1); box = bpy.context.object; box.scale = (9, 9, 9); box.location = (0, 0, low - 4.5); bpy.ops.object.transform_apply(scale=True)
cutout(shown['inferiorVenaCava'], box); bpy.data.objects.remove(box)
if mode == 'cut':
    def slab(v):
        n = Vector(v[:3]).normalized(); p = (Vector(v[3:]) - CENTER) * K
        bpy.ops.mesh.primitive_cube_add(size=8); box = bpy.context.object
        box.matrix_world = Matrix.Translation(p + n * 4) @ n.to_track_quat('Z', 'Y').to_matrix().to_4x4(); bpy.ops.object.transform_apply(location=True, rotation=True)
        box.data.materials.append(M['cutface']); return n, p, box
    cuts = {False: slab(plane), True: slab(plane2)}
    for k in ('leftVentricle', 'septum', 'rightVentricle', 'rightAtrium', 'leftAtrium', 'papillaryRight', 'papillaryLeft', 'aorta', 'pulmonaryTrunk', 'tricuspid', 'pulmonaryValve', 'coronaryArteries', 'cardiacVeins', 'superiorVenaCava', 'inferiorVenaCava'):
        o = shown[k]; n, p, box = cuts[k in ('rightVentricle', 'septum', 'papillaryRight', 'tricuspid', 'pulmonaryValve')]
        if k in ('leftVentricle', 'septum', 'rightVentricle', 'rightAtrium', 'leftAtrium', 'papillaryRight', 'papillaryLeft', 'aorta', 'pulmonaryTrunk'): cutout(o, box)
        else:
            bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.bisect_plane(bm, geom=bm.verts[:]+bm.edges[:]+bm.faces[:], plane_co=p, plane_no=n, clear_outer=True); bm.to_mesh(o.data); bm.free()
    for c in cuts.values(): bpy.data.objects.remove(c[2])
for k, o in shown.items():
    for f in o.data.polygons: f.use_smooth = True
    print('PART', k, len(o.data.polygons))
print('MODEL', round(time.time() - t, 1), 's')
bpy.ops.wm.save_as_mainfile(filepath=f'{out}-{mode}.blend', compress=True)
