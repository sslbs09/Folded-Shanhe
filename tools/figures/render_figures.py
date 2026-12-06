"""Render all six Godot GLBs in Blender, without starting the Godot project.

Optionally pass a different GLB directory and output directory after Blender's --.
"""
from pathlib import Path
import math
import sys

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
PEOPLE = ('mao', 'zhou_enlai', 'zhang_wentian', 'zhu_de', 'wang_jiaxiang', 'chen_yun')
args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
assets = Path(args[0]) if args else ROOT / 'assets/figures/generated'
output = Path(args[1]) if len(args) > 1 else ROOT.parents[1] / 'validation/figures'
output.mkdir(parents=True, exist_ok=True)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
models = []
for name in PEOPLE:
    existing = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=str(assets / (name + '.glb')))
    group = set(bpy.context.scene.objects) - existing
    pivot = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(pivot)
    for obj in group:
        if obj.parent is None:
            obj.parent = pivot
    body = next(obj for obj in group if obj.type == 'MESH' and obj.name.startswith('AnatomicalSkin'))
    peak = max((body.matrix_world @ Vector(v)).z for v in body.bound_box)
    models.append((pivot, peak))

bpy.ops.mesh.primitive_plane_add(size=120)
floor = bpy.context.object
floor.location.z = -.002
mat = bpy.data.materials.new('Warm charcoal stage')
mat.use_nodes = True
ps = mat.node_tree.nodes.get('Principled BSDF')
ps.inputs['Base Color'].default_value = (.122,.109,.087,1)
ps.inputs['Roughness'].default_value = .87
floor.data.materials.append(mat)
scene = bpy.context.scene
scene.render.engine = 'CYCLES'
scene.cycles.samples = 16
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 4
try:
    cycles = bpy.context.preferences.addons['cycles'].preferences
    cycles.compute_device_type = 'OPTIX'
    cycles.refresh_devices()
    if any(device.type == 'OPTIX' for device in cycles.devices):
        for device in cycles.devices:
            device.use = device.type == 'OPTIX'
        scene.cycles.device = 'GPU'
except (AttributeError, RuntimeError, TypeError):
    pass
scene.world.use_nodes = True
background = scene.world.node_tree.nodes.get('Background')
background.inputs['Color'].default_value = (.26,.28,.31,1)
background.inputs['Strength'].default_value = .38
scene.view_settings.view_transform = 'AgX'
for pos, energy, size, color in [
    ((-3,-4.2,4.6), 680, 4.3, (1,.88,.72)),
    ((3,-2.5,3.2), 280, 3.5, (.80,.86,1)),
    ((0,2.2,3.4), 380, 2.7, (1,.95,.84)),
]:
    bpy.ops.object.light_add(type='AREA', location=pos)
    obj = bpy.context.object
    obj.data.energy, obj.data.size, obj.data.color = energy, size, color
    obj.rotation_euler = (Vector((0,0,1.1)) - obj.location).to_track_quat('-Z','Y').to_euler()

bpy.ops.object.camera_add()
camera = bpy.context.object
scene.camera = camera
camera.data.type = 'ORTHO'
scene.render.resolution_percentage = 100

def render(name, span, resolution, location, target):
    camera.location = location
    camera.rotation_euler = (Vector(target) - camera.location).to_track_quat('-Z','Y').to_euler()
    camera.data.ortho_scale = span
    scene.render.resolution_x, scene.render.resolution_y = resolution
    scene.render.filepath = str(output / (name + '.png'))
    bpy.ops.render.render(write_still=True)

for i, (pivot, _) in enumerate(models):
    pivot.location = ((i-2.5)*.63, 0, 0)
    pivot.rotation_euler.z = math.radians((-12, 12, -16, 13, -21, 12)[i])
render('preview_ensemble', 4.02, (2000,1050), (0,-7,1.9), (0,0,.83))

for i, (pivot, peak) in enumerate(models):
    pivot.location = ((i-2.5)*.37, 0, 1.64-peak)
    pivot.rotation_euler.z = 0
render('preview_faces', 2.24, (2400,510), (0,-6.0,1.60), (0,0,1.495))

for i, (pivot, _) in enumerate(models):
    pivot.rotation_euler.z = math.radians((34,-33,33,-33,34,-34)[i])
render('preview_faces_oblique', 2.24, (2400,510), (0,-6,2.34), (0,0,1.495))
