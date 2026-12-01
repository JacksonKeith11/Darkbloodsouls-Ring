"""Build the Clockwork Knight in Blender (run headless).

blender -b -P build_clockwork.py -- OUT_DIR      -> OUT_DIR/clockwork.glb (+ .blend)

A brass automaton knight about 2.9 m tall: a barrel chest with a glowing clock dial, a great helm
with a lit visor and a gear for a crest, a tower shield on the left arm and a long sword in the right.
Every part is rigidly bound (weight 1.0) to one bone and coloured with vertex colours. The dial, the
visor and the sword's fuller share one emissive material, which the game flares as its parry tell.
The winding key on its back is built by the game (it turns, faster as the knight winds up).

The left arm's REST pose is already its guard (forearm across the front, the shield facing forward),
so the shield can be modelled where it's held; poses rotate it from there. The sword hangs on its own
bone ("sword", a child of hand.R) like the player's.

Faces -Y (Blender front), Z up, left = +X. Actions at 30 fps; the frame numbers the game uses are in
scripts/clockwork.gd (`attacks`).
"""
import bpy, bmesh, math, os, sys
from mathutils import Vector, Euler

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp/clockwork"
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30

# ---------------------------------------------------------------- skeleton
SWORD_DIR = Vector((0, -0.92, -0.32)).normalized()
GRIP = Vector((-0.42, -0.09, 1.34))
BONES = {
    "root":  ((0, 0, 0),         (0, 0, 0.4),       None),
    "hips":  ((0, 0, 1.4),       (0, 0, 1.62),      "root"),
    "spine": ((0, 0, 1.62),      (0, 0, 1.98),      "hips"),
    "chest": ((0, 0, 1.98),      (0, 0, 2.36),      "spine"),
    "head":  ((0, -0.03, 2.36),  (0, -0.03, 2.8),   "chest"),
    "shoulder.R":  ((-0.12, 0, 2.24), (-0.34, 0, 2.24), "chest"),
    "upper_arm.R": ((-0.34, 0, 2.2),  (-0.4, 0, 1.8),   "shoulder.R"),
    "forearm.R":   ((-0.4, 0, 1.8),   (-0.42, -0.04, 1.42), "upper_arm.R"),
    "hand.R":      ((-0.42, -0.04, 1.42), (-0.42, -0.07, 1.27), "forearm.R"),
    # the guard arm: at rest the forearm already crosses the front, holding the shield up
    "shoulder.L":  ((0.12, 0, 2.24),  (0.34, 0, 2.24),  "chest"),
    "upper_arm.L": ((0.34, 0, 2.2),   (0.38, -0.22, 1.86), "shoulder.L"),
    "forearm.L":   ((0.38, -0.22, 1.86), (0.2, -0.55, 1.9), "upper_arm.L"),
    "hand.L":      ((0.2, -0.55, 1.9), (0.12, -0.66, 1.9), "forearm.L"),
    "sword": (tuple(GRIP), tuple(GRIP + SWORD_DIR * 1.95), "hand.R"),
}
for s, sx in (("L", 1), ("R", -1)):
    BONES[f"thigh.{s}"] = ((0.16 * sx, 0, 1.38), (0.17 * sx, 0, 0.78), "hips")
    BONES[f"shin.{s}"] = ((0.17 * sx, 0, 0.78), (0.17 * sx, 0.03, 0.15), f"thigh.{s}")
    BONES[f"foot.{s}"] = ((0.17 * sx, 0.03, 0.15), (0.17 * sx, -0.26, 0.05), f"shin.{s}")

arm_data = bpy.data.armatures.new("ClockworkRig")
arm = bpy.data.objects.new("ClockworkRig", arm_data)
scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
for name, (h, t, p) in BONES.items():
    eb = arm_data.edit_bones.new(name)
    eb.head, eb.tail = Vector(h), Vector(t)
    eb.roll = 0
for name, (h, t, p) in BONES.items():
    if p:
        arm_data.edit_bones[name].parent = arm_data.edit_bones[p]
bpy.ops.object.mode_set(mode="OBJECT")

# ---------------------------------------------------------------- materials and parts
def material(name, emit=None, metallic=0.2, rough=0.7):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    ca = nt.nodes.new("ShaderNodeVertexColor")
    ca.layer_name = "Col"
    nt.links.new(ca.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    if emit:
        bsdf.inputs["Emission Color"].default_value = emit
        bsdf.inputs["Emission Strength"].default_value = 5.0
    return m

BRASS_M = material("Brass", metallic=0.75, rough=0.35)
IRON_M = material("Iron", metallic=0.6, rough=0.45)
GLOW = material("Dial", emit=(1.0, 0.68, 0.22, 1))

BRASS = (0.72, 0.52, 0.22)
BRASS_D = (0.46, 0.32, 0.12)
IRON = (0.2, 0.2, 0.23)
IRON_L = (0.38, 0.38, 0.42)
STEEL = (0.62, 0.64, 0.68)
LIGHT = (1.0, 0.78, 0.36)

parts = []

def finish(bm, bone, color, mat=BRASS_M):
    me = bpy.data.meshes.new(f"p_{bone}")
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = False
    me.materials.append(mat)
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    c = Vector(color)
    for poly in me.polygons:
        shade = 0.8 + 0.2 * max(-1.0, min(1.0, poly.normal.z))
        for li in poly.loop_indices:
            col.data[li].color = (c.x * shade, c.y * shade, c.z * shade, 1)
    ob = bpy.data.objects.new(me.name, me)
    scene.collection.objects.link(ob)
    vg = ob.vertex_groups.new(name=bone)
    vg.add(list(range(len(me.vertices))), 1.0, "REPLACE")
    parts.append(ob)

def box(bone, center, size, color, rot=(0, 0, 0), taper=1.0, taper_bottom=1.0, mat=BRASS_M, bevel=True):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        k = taper if v.co.z > 0 else taper_bottom
        v.co = Vector((v.co.x * size[0] * k, v.co.y * size[1] * k, v.co.z * size[2]))
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(0.02, min(size) * 0.15), segments=1,
                        affect="EDGES", clamp_overlap=True)
    bmesh.ops.rotate(bm, verts=bm.verts[:], cent=(0, 0, 0), matrix=Euler([math.radians(a) for a in rot]).to_matrix())
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(center))
    finish(bm, bone, color, mat)

def _align(bm, a, b):
    a, b = Vector(a), Vector(b)
    q = (b - a).normalized().to_track_quat("Z", "Y")
    bmesh.ops.rotate(bm, verts=bm.verts[:], cent=(0, 0, 0), matrix=q.to_matrix())
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=(a + b) / 2)

def seg(bone, a, b, r, color, sides=8, taper=1.0, mat=BRASS_M):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=r, radius2=r * taper,
                          depth=(Vector(b) - Vector(a)).length)
    _align(bm, a, b)
    finish(bm, bone, color, mat)

def slab(bone, a, b, w, t, color, mat=BRASS_M):
    """A flat bar from a to b: `w` wide across X, `t` thick (a blade)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    length = (Vector(b) - Vector(a)).length
    for v in bm.verts:
        v.co = Vector((v.co.x * w, v.co.y * t, v.co.z * length))
    _align(bm, a, b)
    finish(bm, bone, color, mat)

def ball(bone, c, r, color, scale=(1, 1, 1), mat=BRASS_M, subdiv=1):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=r)
    for v in bm.verts:
        v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2]))
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(c))
    finish(bm, bone, color, mat)

def gear(bone, center, axis, r, thick, teeth, color, mat=BRASS_M):
    """A gear: a disc with square teeth round its rim, facing along `axis` ('x' or 'y')."""
    c = Vector(center)
    d = Vector((1, 0, 0)) if axis == "x" else Vector((0, 1, 0))
    seg(bone, c - d * thick / 2, c + d * thick / 2, r, color, sides=max(12, teeth), mat=mat)
    for i in range(teeth):
        a = math.tau * i / teeth
        if axis == "x":
            p = c + Vector((0, math.cos(a) * r, math.sin(a) * r))
            box(bone, p, (thick, 0.05, 0.05), color, rot=(math.degrees(-a), 0, 0), mat=mat, bevel=False)
        else:
            p = c + Vector((math.cos(a) * r, 0, math.sin(a) * r))
            box(bone, p, (0.05, thick, 0.05), color, rot=(0, math.degrees(a), 0), mat=mat, bevel=False)

# --- torso: faulds, a stack of gears for a waist, a brass barrel chest with the clock dial
box("hips", (0, 0, 1.47), (0.62, 0.42, 0.22), BRASS, taper_bottom=1.1)
for i, z in enumerate((1.36, 1.28)):
    box("hips", (0, -0.2, z), (0.5 - 0.06 * i, 0.06, 0.1), BRASS_D, rot=(-8, 0, 0))
seg("spine", (0, 0, 1.62), (0, 0, 1.98), 0.22, IRON, sides=10, mat=IRON_M)
gear("spine", (0, 0, 1.72), "y", 0.26, 0.42, 14, BRASS_D)
gear("spine", (0, 0, 1.88), "y", 0.28, 0.44, 14, BRASS_D)
box("chest", (0, 0, 2.16), (0.8, 0.54, 0.52), BRASS, taper=1.1, taper_bottom=0.88)
box("chest", (0, 0.02, 2.4), (0.6, 0.44, 0.1), IRON_L, mat=IRON_M)                      # gorget
seg("chest", (0, -0.27, 2.17), (0, -0.3, 2.17), 0.21, BRASS_D, sides=20)                 # dial rim
seg("chest", (0, -0.29, 2.17), (0, -0.315, 2.17), 0.18, LIGHT, sides=20, mat=GLOW)      # the dial
box("chest", (0.0, -0.325, 2.22), (0.02, 0.012, 0.12), IRON, mat=IRON_M, bevel=False)    # its hands
box("chest", (0.04, -0.325, 2.16), (0.09, 0.012, 0.018), IRON, rot=(0, -30, 0), mat=IRON_M, bevel=False)
for i in range(12):                                                                        # rivets
    a = math.tau * i / 12
    ball("chest", (math.cos(a) * 0.245, -0.285, 2.17 + math.sin(a) * 0.245), 0.018, IRON_L, mat=IRON_M, subdiv=0)
box("chest", (0, 0.3, 2.18), (0.42, 0.12, 0.32), IRON, mat=IRON_M)                       # the back vent
for sx in (1, -1):
    seg("chest", (0.14 * sx, 0.33, 2.25), (0.14 * sx, 0.38, 2.62), 0.045, BRASS_D, sides=8)  # pipes
    seg("chest", (0.14 * sx, 0.38, 2.6), (0.14 * sx, 0.39, 2.66), 0.06, IRON, sides=8, mat=IRON_M)

# --- the great helm: a lit visor slit and a gear crest
seg("head", (0, -0.03, 2.38), (0, -0.03, 2.72), 0.17, BRASS, sides=10, taper=0.92)
ball("head", (0, -0.03, 2.72), 0.155, BRASS, scale=(1, 1, 0.6))
box("head", (0, -0.17, 2.52), (0.2, 0.06, 0.24), IRON_L, mat=IRON_M)                      # faceplate
box("head", (0, -0.205, 2.58), (0.18, 0.02, 0.028), LIGHT, mat=GLOW, bevel=False)          # visor slit
box("head", (0, -0.205, 2.5), (0.02, 0.02, 0.1), IRON, mat=IRON_M, bevel=False)
gear("head", (0, -0.03, 2.86), "x", 0.12, 0.03, 10, BRASS_D)

# --- arms: domed pauldrons with gear rims, brass sleeves, iron joints and pistons
for s, sx in (("L", 1), ("R", -1)):
    ball(f"shoulder.{s}", (0.36 * sx, 0, 2.28), 0.17, BRASS, scale=(1.1, 1.05, 0.8))
    gear(f"shoulder.{s}", (0.4 * sx, 0, 2.2), "x", 0.15, 0.04, 10, BRASS_D)
seg("upper_arm.R", (-0.34, 0, 2.18), (-0.4, 0, 1.82), 0.1, BRASS, sides=8)
seg("upper_arm.R", (-0.27, 0.06, 2.12), (-0.33, 0.05, 1.82), 0.025, IRON_L, sides=6, mat=IRON_M)  # piston
ball("upper_arm.R", (-0.4, 0, 1.8), 0.09, IRON, mat=IRON_M)
seg("forearm.R", (-0.4, 0, 1.78), (-0.42, -0.04, 1.44), 0.095, BRASS, sides=8, taper=0.9)
box("hand.R", (-0.42, -0.06, 1.33), (0.12, 0.13, 0.15), IRON, mat=IRON_M)
seg("upper_arm.L", (0.34, 0, 2.18), (0.38, -0.21, 1.88), 0.1, BRASS, sides=8)
ball("upper_arm.L", (0.38, -0.22, 1.86), 0.09, IRON, mat=IRON_M)
seg("forearm.L", (0.37, -0.24, 1.86), (0.21, -0.54, 1.9), 0.095, BRASS, sides=8, taper=0.9)
box("hand.L", (0.16, -0.6, 1.9), (0.13, 0.12, 0.13), IRON, mat=IRON_M)

# --- the tower shield, held in front by the guard arm, a clock face on it
box("forearm.L", (0.12, -0.7, 1.74), (0.92, 0.06, 1.38), IRON, mat=IRON_M)               # the iron rim, behind
box("forearm.L", (0.12, -0.75, 1.74), (0.84, 0.08, 1.3), BRASS)                           # the face
box("forearm.L", (0.12, -0.795, 1.74), (0.7, 0.02, 1.16), BRASS_D)                        # a sunk panel
seg("forearm.L", (0.12, -0.8, 1.86), (0.12, -0.83, 1.86), 0.22, BRASS, sides=20)         # the emblem
gear("forearm.L", (0.12, -0.835, 1.86), "y", 0.16, 0.03, 12, IRON_L, mat=IRON_M)
for z in (1.22, 2.26):
    box("forearm.L", (0.12, -0.8, z), (0.86, 0.03, 0.06), IRON, mat=IRON_M)

# --- legs: brass greaves, iron knees, heavy feet
for s, sx in (("L", 1), ("R", -1)):
    seg(f"thigh.{s}", (0.16 * sx, 0, 1.38), (0.17 * sx, 0, 0.8), 0.145, BRASS, sides=8, taper=0.85)
    box(f"thigh.{s}", (0.17 * sx, -0.1, 1.2), (0.2, 0.05, 0.22), BRASS_D, rot=(-8, 0, 0))
    ball(f"thigh.{s}", (0.17 * sx, -0.02, 0.78), 0.1, IRON, mat=IRON_M)
    seg(f"shin.{s}", (0.17 * sx, 0, 0.76), (0.17 * sx, 0.03, 0.18), 0.13, BRASS, sides=8, taper=0.82)
    box(f"shin.{s}", (0.17 * sx, -0.09, 0.5), (0.1, 0.04, 0.42), BRASS_D)
    box(f"foot.{s}", (0.17 * sx, -0.08, 0.07), (0.22, 0.44, 0.14), IRON, mat=IRON_M)
    box(f"foot.{s}", (0.17 * sx, -0.3, 0.06), (0.18, 0.08, 0.1), BRASS_D, taper=0.6)

# --- the sword: a long blade with a glowing fuller, a brass crossguard
seg("sword", GRIP - SWORD_DIR * 0.12, GRIP + SWORD_DIR * 0.2, 0.035, IRON, sides=6, mat=IRON_M)
ball("sword", GRIP - SWORD_DIR * 0.15, 0.05, BRASS)
slab("sword", GRIP + SWORD_DIR * 0.2, GRIP + SWORD_DIR * 0.25, 0.44, 0.06, BRASS)
slab("sword", GRIP + SWORD_DIR * 0.25, GRIP + SWORD_DIR * 1.92, 0.13, 0.035, STEEL, mat=IRON_M)
slab("sword", GRIP + SWORD_DIR * 0.32, GRIP + SWORD_DIR * 1.62, 0.025, 0.045, LIGHT, mat=GLOW)

bpy.ops.object.select_all(action="DESELECT")
for ob in parts:
    ob.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.join()
body = bpy.context.active_object
body.name = body.data.name = "Clockwork"
body.parent = arm
mod = body.modifiers.new("Armature", "ARMATURE")
mod.object = arm

# ---------------------------------------------------------------- posing
# Rotations in ARMATURE axes relative to the parent's posed frame (front is -Y):
#   X: upward bones pitch forward with +; hanging limbs swing forward with -
#   Y: left limbs raise sideways with -, right limbs with +
#   Z: + turns the torso to its own left
def mirror(pose):
    out = dict(pose)
    for k, v in pose.items():
        if k.endswith(".L"):
            r, l = v.get("rot", (0, 0, 0)), v.get("loc", (0, 0, 0))
            out[k[:-2] + ".R"] = {"rot": (r[0], -r[1], -r[2]), "loc": (-l[0], l[1], l[2])}
    return out

def merge(*poses):
    out = {}
    for p in poses:
        out.update(p)
    return out

def apply_pose(pose, frame, interp=None, easing=None):
    for pb in arm.pose.bones:
        spec = pose.get(pb.name, {})
        r = [math.radians(a) for a in spec.get("rot", (0, 0, 0))]
        R = pb.bone.matrix_local.to_quaternion()
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = R.inverted() @ Euler(r, "XYZ").to_quaternion() @ R
        pb.location = R.inverted() @ Vector(spec.get("loc", (0, 0, 0)))
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        pb.keyframe_insert("location", frame=frame)
    if interp:
        for fc in arm.animation_data.action.fcurves:
            for kp in fc.keyframe_points:
                if int(round(kp.co.x)) == frame:
                    kp.interpolation = interp
                    if easing:
                        kp.easing = easing

def make_action(name, keys):
    arm.animation_data_create()
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    for k in keys:
        apply_pose(k[1], k[0], k[2] if len(k) > 2 else None, k[3] if len(k) > 3 else None)
    return act

# the guard: left foot forward, the shield up (its rest pose), the sword held low and ready
LEGS = {"thigh.L": {"rot": (-16, -5, 0)}, "shin.L": {"rot": (22, 0, 0)}, "foot.L": {"rot": (-6, 0, 0)},
        "thigh.R": {"rot": (8, 5, 0)}, "shin.R": {"rot": (16, 0, 0)}, "foot.R": {"rot": (-22, 0, 0)}}
BASE = merge(LEGS, {
    "hips": {"loc": (0, 0, -0.06)}, "spine": {"rot": (4, 0, 0)}, "chest": {"rot": (4, 0, 0)}, "head": {"rot": (-6, 0, 0)},
    "upper_arm.R": {"rot": (-22, 14, 0)}, "forearm.R": {"rot": (-40, 0, 0)}, "hand.R": {"rot": (38, 0, 0)},
})
lunge = {"hips": {"loc": (0, -0.08, -0.14)},
         "thigh.L": {"rot": (-40, -4, 0)}, "shin.L": {"rot": (48, 0, 0)}, "foot.L": {"rot": (-8, 0, 0)},
         "thigh.R": {"rot": (24, 4, 0)}, "shin.R": {"rot": (18, 0, 0)}, "foot.R": {"rot": (-40, 0, 0)}}
wide = mirror({"thigh.L": {"rot": (-24, -8, 0)}, "shin.L": {"rot": (34, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)}})

def pose(**bones):
    out = dict(BASE)
    for k, v in bones.items():
        out[k.replace("_L", ".L").replace("_R", ".R")] = v
    return out

# --- idle: a mechanical breath and a tick of the head, 4 s
make_action("Idle", [(0, BASE),
                     (40, pose(hips={"loc": (0, 0, -0.08)}, chest={"rot": (6, 0, 0)}, head={"rot": (-8, 0, 6)})),
                     (80, pose(chest={"rot": (3, 0, -3)}, head={"rot": (-4, 0, -6)})), (120, BASE)])

# --- walk: a heavy march behind the shield, 1.2 s
def step(lead):
    o = "R" if lead == "L" else "L"
    sg = 1 if lead == "L" else -1
    return merge(BASE, {"hips": {"loc": (0, 0, -0.1), "rot": (0, 0, 5 * sg)}, "chest": {"rot": (6, 0, -5 * sg)},
                        f"thigh.{lead}": {"rot": (-30, 0, 0)}, f"shin.{lead}": {"rot": (10, 0, 0)}, f"foot.{lead}": {"rot": (16, 0, 0)},
                        f"thigh.{o}": {"rot": (18, 0, 0)}, f"shin.{o}": {"rot": (26, 0, 0)}, f"foot.{o}": {"rot": (-12, 0, 0)}})

def passing(stance):
    o = "R" if stance == "L" else "L"
    return merge(BASE, {"hips": {"loc": (0, 0, -0.02)},
                        f"thigh.{stance}": {"rot": (-2, 0, 0)}, f"shin.{stance}": {"rot": (4, 0, 0)},
                        f"thigh.{o}": {"rot": (-28, 0, 0)}, f"shin.{o}": {"rot": (54, 0, 0)}, f"foot.{o}": {"rot": (-18, 0, 0)}})

make_action("Walk", [(0, step("L")), (9, passing("L")), (18, step("R")), (27, passing("R")), (36, step("L"))])

# --- thrust: draws the sword back at the hip behind the shield, then lunges (windup f20, live 22-30)
th_draw = merge(BASE, {"hips": {"loc": (0, 0.05, -0.1)}, "spine": {"rot": (2, 0, -10)}, "chest": {"rot": (0, 0, -24)},
                       "head": {"rot": (-6, 0, 20)},
                       "upper_arm.R": {"rot": (35, 15, 0)}, "forearm.R": {"rot": (-100, 0, 0)}, "hand.R": {"rot": (40, 0, 0)}})
th_draw2 = merge(th_draw, {"chest": {"rot": (-2, 0, -30)}, "hips": {"loc": (0, 0.08, -0.12)}})
th_stab = merge(BASE, lunge, {"spine": {"rot": (8, 0, 6)}, "chest": {"rot": (12, 0, 14)}, "head": {"rot": (-14, 0, -10)},
                              "upper_arm.R": {"rot": (-72, 6, 0)}, "forearm.R": {"rot": (-5, 0, 0)}, "hand.R": {"rot": (58, 0, 0)}})
make_action("Thrust", [(0, BASE), (12, th_draw), (20, th_draw2, "QUAD", "EASE_IN"), (26, th_stab),
                       (30, merge(th_stab, {"chest": {"rot": (14, 0, 16)}})), (46, th_stab), (60, BASE)])

# --- sweep: cocks the sword back to the right, cuts flat across to the left (windup f22, live 26-34)
sw_wind = merge(BASE, wide, {"hips": {"loc": (0, 0, -0.12), "rot": (0, 0, -12)}, "spine": {"rot": (4, 0, -16)},
                             "chest": {"rot": (4, 0, -42)}, "head": {"rot": (-6, 0, 36)},
                             "upper_arm.R": {"rot": (-52, 78, 0)}, "forearm.R": {"rot": (-20, 0, 0)}, "hand.R": {"rot": (30, 0, 0)}})
sw_hit = merge(BASE, lunge, {"hips": {"loc": (0, -0.06, -0.16), "rot": (0, 0, 12)}, "spine": {"rot": (8, 0, 16)},
                             "chest": {"rot": (10, 0, 42)}, "head": {"rot": (-10, 0, -36)},
                             "upper_arm.R": {"rot": (-74, -22, 0)}, "forearm.R": {"rot": (-8, 0, 0)}, "hand.R": {"rot": (95, 0, 0)}})
sw_follow = merge(sw_hit, {"chest": {"rot": (12, 0, 52)}, "upper_arm.R": {"rot": (-72, -34, 0)}})
make_action("Sweep", [(0, BASE), (22, sw_wind), (26, merge(sw_wind, {"chest": {"rot": (4, 0, -46)}}), "CUBIC", "EASE_IN"),
                      (32, sw_hit), (38, sw_follow), (66, BASE)])

# --- shield bash: loads the shield back, then drives it forward (windup f10, live 13-18)
bash_load = merge(BASE, {"hips": {"loc": (0, 0.06, -0.08), "rot": (0, 0, 10)}, "chest": {"rot": (-4, 0, 22)},
                         "upper_arm.L": {"rot": (24, 0, 0)}, "head": {"rot": (-6, 0, -12)}})
bash_hit = merge(BASE, lunge, {"hips": {"loc": (0, -0.14, -0.14), "rot": (0, 0, -6)}, "chest": {"rot": (10, 0, -16)},
                               "upper_arm.L": {"rot": (-34, 0, 0)}, "head": {"rot": (-12, 0, 6)}})
make_action("Bash", [(0, BASE), (10, bash_load), (15, bash_hit, "QUAD", "EASE_OUT"), (19, bash_hit), (48, BASE)])

# --- triple: three swift cuts, high-right to low-left, a backhand, then an overhead (live 11-15, 31-35, 55-60)
c1_up = merge(BASE, {"spine": {"rot": (-2, 0, -8)}, "chest": {"rot": (-6, 0, -22)}, "head": {"rot": (-4, 0, 16)},
                     "upper_arm.R": {"rot": (-150, 30, 0)}, "forearm.R": {"rot": (-40, 0, 0)}, "hand.R": {"rot": (-5, 0, 0)}})
c1_dn = merge(BASE, lunge, {"spine": {"rot": (10, 0, 8)}, "chest": {"rot": (16, 0, 24)}, "head": {"rot": (-16, 0, -12)},
                            "upper_arm.R": {"rot": (-62, -12, 0)}, "forearm.R": {"rot": (-10, 0, 0)}, "hand.R": {"rot": (28, 0, 0)}})
c2_wind = merge(BASE, lunge, {"chest": {"rot": (8, 0, 30)}, "head": {"rot": (-10, 0, -24)},
                              "upper_arm.R": {"rot": (-55, -40, 0)}, "forearm.R": {"rot": (-30, 0, 0)}, "hand.R": {"rot": (10, 0, 0)}})
c2_hit = merge(BASE, lunge, {"chest": {"rot": (8, 0, -32)}, "head": {"rot": (-10, 0, 26)},
                             "upper_arm.R": {"rot": (-78, 76, 0)}, "forearm.R": {"rot": (-8, 0, 0)}, "hand.R": {"rot": (18, 0, 0)}})
c3_up = merge(BASE, {"hips": {"loc": (0, 0.03, 0)}, "spine": {"rot": (-8, 0, 0)}, "chest": {"rot": (-16, 0, -4)},
                     "upper_arm.R": {"rot": (-170, 8, 0)}, "forearm.R": {"rot": (-25, 0, 0)}, "hand.R": {"rot": (30, 0, 0)}})
c3_dn = merge(BASE, lunge, {"hips": {"loc": (0, -0.1, -0.26)}, "spine": {"rot": (16, 0, 2)}, "chest": {"rot": (30, 0, 4)},
                            "head": {"rot": (-30, 0, 0)},
                            "upper_arm.R": {"rot": (-96, 5, 0)}, "forearm.R": {"rot": (-6, 0, 0)}, "hand.R": {"rot": (40, 0, 0)}})
make_action("Triple", [(0, BASE), (8, c1_up), (13, c1_dn, "QUAD", "EASE_OUT"), (20, c1_dn), (28, c2_wind),
                       (33, c2_hit, "QUAD", "EASE_OUT"), (40, c2_hit), (50, c3_up), (57, c3_dn, "QUAD", "EASE_OUT"),
                       (62, merge(c3_dn, {"chest": {"rot": (32, 0, 4)}})), (84, c3_dn), (104, BASE)])

# --- charge: crouches behind the shield, sword levelled, and runs at you (run f20-52), skids to a stop
ch_set = merge(BASE, {"hips": {"loc": (0, 0, -0.2)}, "spine": {"rot": (14, 0, 0)}, "chest": {"rot": (14, 0, 0)},
                      "head": {"rot": (-24, 0, 0)},
                      "thigh.L": {"rot": (-44, -5, 0)}, "shin.L": {"rot": (62, 0, 0)}, "foot.L": {"rot": (-14, 0, 0)},
                      "thigh.R": {"rot": (-4, 5, 0)}, "shin.R": {"rot": (52, 0, 0)}, "foot.R": {"rot": (-40, 0, 0)},
                      "upper_arm.R": {"rot": (-70, 10, 0)}, "forearm.R": {"rot": (-15, 0, 0)}, "hand.R": {"rot": (22, 0, 0)}})
def ch_step(lead):
    o = "R" if lead == "L" else "L"
    return merge(ch_set, {"hips": {"loc": (0, -0.04, -0.14)},
                          f"thigh.{lead}": {"rot": (-50, 0, 0)}, f"shin.{lead}": {"rot": (30, 0, 0)}, f"foot.{lead}": {"rot": (10, 0, 0)},
                          f"thigh.{o}": {"rot": (30, 0, 0)}, f"shin.{o}": {"rot": (40, 0, 0)}, f"foot.{o}": {"rot": (-20, 0, 0)}})
make_action("Charge", [(0, BASE), (14, ch_set), (20, ch_step("L")), (26, ch_step("R")), (32, ch_step("L")),
                       (38, ch_step("R")), (44, ch_step("L")), (50, ch_step("R")), (56, merge(ch_set, lunge)),
                       (84, BASE)])

# --- poise break: reels, a spring goes, drops to one knee (frames 16-100 are the critical-hit window), rises
st_reel = pose(hips={"loc": (0, 0.12, -0.06)}, spine={"rot": (-8, 0, 0)}, chest={"rot": (-16, 0, 6)}, head={"rot": (12, 0, 8)})
kneel = merge(BASE, {"hips": {"loc": (0, 0.05, -0.56)}, "spine": {"rot": (20, 0, 0)}, "chest": {"rot": (22, 0, 0)},
                     "head": {"rot": (14, 0, 10)},
                     "thigh.L": {"rot": (-84, -4, 0)}, "shin.L": {"rot": (86, 0, 0)}, "foot.L": {"rot": (-2, 0, 0)},
                     "thigh.R": {"rot": (6, 4, 0)}, "shin.R": {"rot": (90, 0, 0)}, "foot.R": {"rot": (-55, 0, 0)},
                     "upper_arm.L": {"rot": (30, 0, 0)},
                     "upper_arm.R": {"rot": (-10, 14, 0)}, "forearm.R": {"rot": (-20, 0, 0)}})
kneel_b = merge(kneel, {"hips": {"loc": (0, 0.05, -0.52)}, "chest": {"rot": (18, 0, 0)}, "head": {"rot": (8, 0, -6)}})
rise = merge(BASE, wide, {"hips": {"loc": (0, 0.03, -0.26)}, "spine": {"rot": (12, 0, 0)}, "chest": {"rot": (14, 0, 0)}})
make_action("Stagger", [(0, BASE), (6, st_reel), (16, kneel, "BOUNCE", "EASE_OUT"), (40, kneel_b), (64, kneel),
                        (88, kneel_b), (100, kneel), (114, rise), (126, BASE)])

# --- overclock (the phase-two roar): vents steam, arms flung wide, head thrown back (impact f30)
oc_brace = merge(BASE, wide, {"hips": {"loc": (0, 0, -0.18)}, "chest": {"rot": (18, 0, 0)}, "head": {"rot": (10, 0, 0)},
                              "upper_arm.L": {"rot": (30, 10, 0)}, "upper_arm.R": {"rot": (10, 20, 0)}})
oc_vent = merge(BASE, wide, {"spine": {"rot": (-10, 0, 0)}, "chest": {"rot": (-20, 0, 0)}, "head": {"rot": (-30, 0, 0)},
                             "upper_arm.L": {"rot": (20, -60, 0)}, "upper_arm.R": {"rot": (-30, 70, 0)}, "forearm.R": {"rot": (-10, 0, 0)}})
oc_shake = merge(oc_vent, {"chest": {"rot": (-17, 3, 2)}, "head": {"rot": (-26, 0, 6)}})
make_action("Roar", [(0, BASE), (16, oc_brace), (30, oc_vent, "BACK", "EASE_OUT"), (38, oc_shake), (46, oc_vent),
                     (54, oc_shake), (62, oc_vent), (75, BASE)])

# --- steam burst (phase two): gathers in, then throws everything wide as the vents blow (release f42)
bu_in = merge(BASE, {"hips": {"loc": (0, 0, -0.26)}, "spine": {"rot": (16, 0, 0)}, "chest": {"rot": (22, 0, 0)},
                     "head": {"rot": (-10, 0, 0)}, "upper_arm.L": {"rot": (20, 0, 0)},
                     "upper_arm.R": {"rot": (-40, -20, 0)}, "forearm.R": {"rot": (-80, 0, 0)}},
              {k: v for k, v in wide.items()})
bu_out = merge(BASE, wide, {"hips": {"loc": (0, 0, -0.08)}, "spine": {"rot": (-8, 0, 0)}, "chest": {"rot": (-14, 0, 0)},
                            "head": {"rot": (-20, 0, 0)},
                            "upper_arm.L": {"rot": (20, -70, 0)}, "upper_arm.R": {"rot": (-40, 85, 0)}, "forearm.R": {"rot": (-10, 0, 0)}})
make_action("Burst", [(0, BASE), (22, bu_in), (38, merge(bu_in, {"chest": {"rot": (26, 0, 0)}})), (42, bu_out, "BACK", "EASE_OUT"),
                      (60, bu_out), (90, BASE)])

# --- gearspin (phase two): the waist turns like a governor, the sword held out, two full turns (live 20-80)
spin_arm = {"upper_arm.R": {"rot": (-62, 74, 0)}, "forearm.R": {"rot": (-8, 0, 0)}, "hand.R": {"rot": (55, 0, 0)},
            "chest": {"rot": (4, 0, 0)}}
def spin_at(angle):
    return merge(BASE, wide, spin_arm, {"hips": {"loc": (0, 0, -0.14), "rot": (0, 0, angle)}})
keys = [(0, BASE), (16, spin_at(-40))]
for i, f in enumerate(range(20, 81, 5)):
    keys.append((f, spin_at(-40 + 60 * (i + 1))))
keys += [(92, merge(spin_at(740), {"head": {"rot": (6, 0, 10)}})), (110, merge(BASE, {"hips": {"loc": (0, 0, -0.06), "rot": (0, 0, 720)}}))]
make_action("Spin", keys)

# --- death: the springs give out: it sags to its knees and topples backwards (held at the end)
d_knees = merge(BASE, {"hips": {"loc": (0, 0, -0.62)}, "spine": {"rot": (10, 0, 0)}, "chest": {"rot": (12, 0, 0)}, "head": {"rot": (24, 0, 0)},
                       "thigh.L": {"rot": (-10, -4, 0)}, "shin.L": {"rot": (95, 0, 0)}, "foot.L": {"rot": (-40, 0, 0)},
                       "thigh.R": {"rot": (-8, 4, 0)}, "shin.R": {"rot": (95, 0, 0)}, "foot.R": {"rot": (-40, 0, 0)},
                       "upper_arm.R": {"rot": (0, 18, 0)}, "upper_arm.L": {"rot": (40, 0, 0)}})
d_down = merge(d_knees, {"hips": {"loc": (0, 0.5, -1.0), "rot": (-75, 0, 0)}, "spine": {"rot": (-6, 0, 0)},
                         "head": {"rot": (-10, 0, 16)}, "upper_arm.R": {"rot": (30, 40, 0)}})
make_action("Death", [(0, BASE), (8, st_reel), (24, d_knees, "BOUNCE", "EASE_OUT"), (44, d_down, "BOUNCE", "EASE_OUT"),
                      (70, d_down)])

# --- flinch (a heavy blow between its attacks): reels away from the side it was struck on, the shield
# knocked aside, recovers (26 f). "FlinchR" is struck from its right: the torso turns to its right.
def flinch_keys(s):
    reel = merge(BASE, {"hips": {"loc": (0.08 * s, 0.14, -0.12)}, "spine": {"rot": (0, 0, -9 * s)},
                        "chest": {"rot": (-4, 0, -22 * s)}, "head": {"rot": (6, 0, -16 * s)},
                        "upper_arm.L": {"rot": (26, -18, 0)}, "upper_arm.R": {"rot": (-10, 30, 0)}})
    settle = merge(reel, {"chest": {"rot": (0, 0, -14 * s)}, "hips": {"loc": (0.05 * s, 0.1, -0.1)}})
    return [(0, BASE, "QUAD", "EASE_OUT"), (5, reel), (11, settle), (26, BASE)]
make_action("FlinchR", flinch_keys(1))
make_action("FlinchL", flinch_keys(-1))

arm.animation_data.action = bpy.data.actions["Idle"]

# ---------------------------------------------------------------- export
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
body.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "clockwork.glb"), export_format="GLB", use_selection=True,
                          export_animation_mode="ACTIONS", export_apply=False, export_yup=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "clockwork.blend"))
print("BONES", len(arm_data.bones), "VERTS", len(body.data.vertices),
      "TRIS", sum(len(p.vertices) - 2 for p in body.data.polygons))
print("ACTIONS", [(a.name, tuple(a.frame_range)) for a in bpy.data.actions])
