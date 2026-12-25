# blender -b MODEL.blend -P turn.py -- OUT SIZE SAMPLES COUNT ONLY   (pictures and a map of parts for each angle)
import bpy, math, sys, time
from mathutils import Vector, Matrix
out, size, samples, count, only = sys.argv[sys.argv.index('--')+1:]
size, samples, count = int(size), int(samples), int(count); only = [int(x) for x in only.split(',')] if only != 'all' else range(count)
s = bpy.context.scene; s.render.engine = 'CYCLES'
pr = bpy.context.preferences.addons['cycles'].preferences; pr.compute_device_type = 'OPTIX'; pr.get_devices()
for d in pr.devices: d.use = d.type == 'OPTIX'
s.cycles.device = 'GPU'; s.render.film_transparent = True; s.render.use_persistent_data = True
s.render.resolution_x = s.render.resolution_y = size
w = bpy.data.worlds.new('w'); s.world = w; w.use_nodes = True; bg = w.node_tree.nodes['Background']; bg.inputs[0].default_value = (.75, .85, 1, 1)
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); s.collection.objects.link(cam); s.camera = cam; cam.data.lens = 78
parts = sorted(o.name for o in s.objects if o.type == 'MESH')
print('PARTS', ','.join(parts))
lights = []
for loc, power, sz, c in (((-4, -5, 5), 520, 3, (1, .95, .9)), ((5, -4, 1), 160, 4, (.8, .9, 1)), ((2, 5, 4), 600, 2, (1, .85, .8))):
    l = bpy.data.lights.new('l', 'AREA'); l.energy, l.size, l.color = power, sz, c
    o = bpy.data.objects.new('l', l); s.collection.objects.link(o); lights.append((o, loc))
AIM = Vector((.12, 0, .06))
def place(o, loc, rig):
    loc = rig @ Vector(loc); o.location = loc; o.rotation_euler = (AIM - loc).to_track_quat('-Z', 'Y').to_euler()
own = {o.name: list(o.data.materials) for o in s.objects if o.type == 'MESH'}
flat = {}
for i, name in enumerate(parts):
    m = bpy.data.materials.new('id' + name); m.use_nodes = True; N = m.node_tree.nodes; N.clear()
    e, x = N.new('ShaderNodeEmission'), N.new('ShaderNodeOutputMaterial'); v = (i + 1) * 10 / 255
    e.inputs[0].default_value = (v, v, v, 1); m.node_tree.links.new(e.outputs[0], x.inputs[0]); flat[name] = m
t = time.time()
for ids in (False, True):
    for name in parts:
        o = bpy.data.objects[name]
        for i in range(len(o.data.materials)): o.data.materials[i] = flat[name] if ids else own[name][i]
    bg.inputs[1].default_value = 0 if ids else .35
    s.cycles.samples = 1 if ids else samples; s.cycles.use_denoising = not ids
    s.cycles.pixel_filter_type = 'BOX' if ids else 'BLACKMAN_HARRIS'; s.cycles.filter_width = .01 if ids else 1.5
    s.view_settings.view_transform = 'Raw' if ids else 'AgX'; s.view_settings.look = 'None' if ids else 'AgX - Medium High Contrast'
    if ids: s.render.resolution_percentage = 50
    for i in only:
        rig = Matrix.Rotation(2 * math.pi * i / count, 4, 'Z')
        place(cam, (.45, -8.9, .75), rig)
        for o, loc in lights: place(o, loc, rig)
        s.render.filepath = f'{out}-{"id" if ids else "rgb"}-{i:02}.png'; bpy.ops.render.render(write_still=True)
print('RENDERED', round(time.time() - t, 1), 's')
