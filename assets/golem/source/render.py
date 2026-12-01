"""Render frames of golem actions.
blender -b out/golem.blend -P render.py -- OUT_DIR VIEW ACTION:f1,f2,... [ACTION:...]
VIEW: front | side | three (3/4)
"""
import bpy, sys, os, math
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
out, view, jobs = args[0], args[1], args[2:]
os.makedirs(out, exist_ok=True)
scene = bpy.context.scene
arm = bpy.data.objects[os.environ.get("ARM", "GolemRig")]
K = float(os.environ.get("CAMSCALE", "1"))

# ground
bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, 0))
g = bpy.context.active_object
gm = bpy.data.materials.new("Ground"); gm.use_nodes = True
b = gm.node_tree.nodes["Principled BSDF"]
b.inputs["Base Color"].default_value = (0.09, 0.085, 0.08, 1); b.inputs["Roughness"].default_value = 1
g.data.materials.append(gm)
# 1 m grid markers so scale/foot sliding is visible
for i in range(-4, 5):
    bpy.ops.mesh.primitive_cube_add(size=1, location=(i, 0, 0.002))
    c = bpy.context.active_object; c.scale = (0.02, 20, 0.002); c.data.materials.append(gm)

# light
bpy.ops.object.light_add(type="SUN", rotation=(math.radians(50), math.radians(10), math.radians(-35)))
sun = bpy.context.active_object; sun.data.energy = 3.5; sun.data.angle = math.radians(4)
w = bpy.data.worlds.new("W"); scene.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.32, 0.36, 0.42, 1)
w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6

# camera
pos = Vector({"front": (0, -12, 2.2), "side": (12, 0, 2.2), "three": (7.5, -9.5, 3.2)}[view]) * K
bpy.ops.object.camera_add(location=pos)
cam = bpy.context.active_object
# TARGET_Z: the height the camera looks at, in metres before CAMSCALE (default 1.7); with LENS, frames a close-up
d = Vector((0, -0.6, float(os.environ.get("TARGET_Z", "1.7")))) * K - cam.location
cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
cam.data.lens = float(os.environ.get("LENS", "55"))
scene.camera = cam

scene.render.engine = os.environ.get("ENGINE", "CYCLES")
if scene.render.engine == "CYCLES":
    scene.cycles.device = "CPU"
    scene.cycles.samples = int(os.environ.get("SAMPLES", "24"))
    scene.cycles.use_denoising = True
scene.render.resolution_x = int(os.environ.get("W", "640"))
scene.render.resolution_y = int(os.environ.get("H", "480"))
scene.view_settings.view_transform = "AgX"

for job in jobs:
    act, frames = job.split(":")
    arm.animation_data.action = bpy.data.actions[act]
    if frames == "all":
        a = bpy.data.actions[act]
        frames = list(range(int(a.frame_range[0]), int(a.frame_range[1]) + 1))
    else:
        frames = [int(f) for f in frames.split(",")]
    for f in frames:
        scene.frame_set(f)
        scene.render.filepath = os.path.join(out, f"{act}_{view}_{f:03d}.png")
        bpy.ops.render.render(write_still=True)
