"""Build the Hollow Executioner in Blender (run headless).

blender -b -P build_executioner.py -- OUT_DIR      -> OUT_DIR/executioner.glb (+ .blend)

A hulking headsman about 3.3 m tall: an iron cage hood with embers for eyes, a bare grey torso
crossed by chains, a leather apron and a long crescent axe. Like the golem and the knight,
every part is rigidly bound (weight 1.0) to one bone, coloured with vertex colours; the eyes
and the axe's edge use one emissive material, which the game flares as its parry tell. The
axe hangs on its own bone ("axe", a child of hand.R): the chain spin scales it to nothing
while the game swings a thrown copy on a chain.

Faces -Y (Blender front), Z up, left = +X. Actions at 30 fps; the frame numbers the game uses
are in scripts/executioner.gd (`attacks`).
"""
import bpy, bmesh, math, os, sys
from mathutils import Vector, Euler

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp/executioner"
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30

# ---------------------------------------------------------------- skeleton
AXE_DIR = Vector((0, -0.35, -0.94)).normalized()
BONES = {
    "root":  ((0, 0, 0),        (0, 0, 0.4),     None),
    "hips":  ((0, 0, 1.62),     (0, 0, 1.92),    "root"),
    "spine": ((0, 0, 1.92),     (0, 0, 2.3),     "hips"),
    "chest": ((0, 0, 2.3),      (0, 0, 2.78),    "spine"),
    "head":  ((0, -0.06, 2.78), (0, -0.06, 3.2), "chest"),
}
SIDE = {
    "shoulder":  ((0.16, 0, 2.66),   (0.46, 0, 2.66),     "chest"),
    "upper_arm": ((0.46, 0, 2.63),   (0.54, 0, 2.1),      "shoulder"),
    "forearm":   ((0.54, 0, 2.1),    (0.57, -0.05, 1.6),  "upper_arm"),
    "hand":      ((0.57, -0.05, 1.6), (0.57, -0.08, 1.4), "forearm"),
    "thigh":     ((0.21, 0, 1.6),    (0.23, 0, 0.9),      "hips"),
    "shin":      ((0.23, 0, 0.9),    (0.23, 0.03, 0.16),  "thigh"),
    "foot":      ((0.23, 0.03, 0.16), (0.23, -0.26, 0.05), "shin"),
}
for n, (h, t, p) in SIDE.items():
    for s, sx in (("L", 1), ("R", -1)):
        par = p if p in BONES else f"{p}.{s}"
        BONES[f"{n}.{s}"] = ((h[0] * sx, h[1], h[2]), (t[0] * sx, t[1], t[2]), par)
GRIP = Vector((-0.57, -0.08, 1.4))
BONES["axe"] = (tuple(GRIP), tuple(GRIP + AXE_DIR * 1.9), "hand.R")

arm_data = bpy.data.armatures.new("ExecutionerRig")
arm = bpy.data.objects.new("ExecutionerRig", arm_data)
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

BODY = material("Body")
IRON = material("Iron", metallic=0.6, rough=0.45)
GLOW = material("Ember", emit=(1.0, 0.32, 0.08, 1))

SKIN = (0.42, 0.38, 0.36)
SKIN_D = (0.3, 0.27, 0.26)
LEATHER = (0.22, 0.14, 0.09)
CLOTH = (0.24, 0.05, 0.05)
IRON_C = (0.2, 0.2, 0.23)
IRON_L = (0.38, 0.38, 0.42)
WOOD = (0.28, 0.18, 0.11)
STEEL = (0.55, 0.57, 0.62)
EMBER = (1.0, 0.45, 0.1)

parts = []

def finish(bm, bone, color, mat=BODY):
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

def box(bone, center, size, color, rot=(0, 0, 0), taper=1.0, taper_bottom=1.0, mat=BODY, bevel=True):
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

def seg(bone, a, b, r, color, sides=8, taper=1.0, mat=BODY):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=r, radius2=r * taper,
                          depth=(Vector(b) - Vector(a)).length)
    _align(bm, a, b)
    finish(bm, bone, color, mat)

def ball(bone, c, r, color, scale=(1, 1, 1), mat=BODY, subdiv=1):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=r)
    for v in bm.verts:
        v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2]))
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(c))
    finish(bm, bone, color, mat)

def blade(bone, grip, direction, color):
    """The crescent axe head, in the plane of the haft and the bone's side, at the haft's end."""
    d = Vector(direction).normalized()
    side = d.cross(Vector((1, 0, 0))).normalized()  # the blade sweeps out to one side of the haft
    pts = []
    for i in range(13):  # the curved cutting edge
        a = math.radians(-70 + 140 * i / 12)
        pts.append(d * (1.62 + 0.36 * math.sin(a)) + side * (0.22 + 0.42 * math.cos(a)))
    pts += [d * 1.95 + side * 0.06, d * 1.45 + side * 0.06]  # back along the haft
    bm = bmesh.new()
    t = 0.035
    top = [bm.verts.new(Vector(grip) + p + Vector((t, 0, 0))) for p in pts]
    bot = [bm.verts.new(Vector(grip) + p - Vector((t, 0, 0))) for p in pts]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((top[i], top[j], bot[j], bot[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    finish(bm, bone, color, IRON)
    # the glowing edge: a thin strip just outside the curve
    bm = bmesh.new()
    edge_o = [bm.verts.new(Vector(grip) + d * (1.62 + 0.39 * math.sin(math.radians(-66 + 132 * i / 12))) +
                           side * (0.22 + 0.46 * math.cos(math.radians(-66 + 132 * i / 12)))) for i in range(13)]
    edge_i = [bm.verts.new(Vector(grip) + d * (1.62 + 0.34 * math.sin(math.radians(-66 + 132 * i / 12))) +
                           side * (0.22 + 0.4 * math.cos(math.radians(-66 + 132 * i / 12)))) for i in range(13)]
    for i in range(12):
        bm.faces.new((edge_o[i], edge_o[i + 1], edge_i[i + 1], edge_i[i]))
    finish(bm, bone, EMBER, GLOW)

# --- torso: pale and broad, crossed by chains, a leather apron below
box("hips", (0, 0, 1.72), (0.72, 0.46, 0.3), LEATHER)
box("hips", (0, -0.25, 1.32), (0.5, 0.05, 0.75), LEATHER, rot=(-4, 0, 0))   # the apron
box("hips", (0, 0.2, 1.4), (0.62, 0.05, 0.55), CLOTH, rot=(5, 0, 0))        # a tattered back skirt
box("spine", (0, -0.03, 2.1), (0.74, 0.52, 0.46), SKIN_D, taper=1.12)          # a heavy gut
box("chest", (0, 0, 2.55), (1.0, 0.6, 0.64), SKIN, taper=1.12, taper_bottom=0.88)  # a barrel chest
for sx in (1, -1):                                                              # trapezius: hunched mass
    box("chest", (0.24 * sx, 0.06, 2.84), (0.34, 0.4, 0.2), SKIN, rot=(0, -22 * sx, 0), taper=0.8)
for k, sx in ((0, 1), (1, -1)):  # chains across the chest, shoulder to hip
    for i in range(7):
        t = i / 6
        p = Vector((0.4 * sx - 0.8 * sx * t, -0.32, 2.8 - 0.52 * t))
        box("chest", tuple(p), (0.1, 0.03, 0.06), IRON_L, rot=(0, 35 * sx, 0), mat=IRON)
box("chest", (0, 0.05, 2.82), (0.56, 0.42, 0.13), IRON_C, mat=IRON)           # iron collar
# the belt: a broad strap with iron rings and a hanging hook
box("hips", (0, 0, 1.86), (0.8, 0.54, 0.12), LEATHER)
box("hips", (0, -0.28, 1.86), (0.16, 0.04, 0.14), IRON_C, mat=IRON)
for x in (-0.28, 0.3):
    bm_ring = bmesh.new()
    bmesh.ops.create_cone(bm_ring, cap_ends=False, segments=8, radius1=0.06, radius2=0.06, depth=0.02)
    bmesh.ops.rotate(bm_ring, verts=bm_ring.verts[:], cent=(0, 0, 0), matrix=Euler((math.radians(90), 0, 0)).to_matrix())
    bmesh.ops.translate(bm_ring, verts=bm_ring.verts[:], vec=(x, -0.28, 1.75))
    finish(bm_ring, "hips", IRON_L, IRON)
for i in range(3):                                                              # a short chain off the belt
    box("hips", (0.34, -0.26, 1.66 - i * 0.09), (0.05, 0.03, 0.08), IRON_L, rot=(0, 0, 20 * (i % 2)), mat=IRON)
# blood stains on the apron, and a ragged hem
box("hips", (0.08, -0.282, 1.25), (0.22, 0.012, 0.3), (0.2, 0.05, 0.04), rot=(-4, 0, 12))
box("hips", (-0.12, -0.282, 1.05), (0.14, 0.012, 0.18), (0.18, 0.05, 0.04), rot=(-4, 0, -8))
for i, x in enumerate((-0.2, -0.07, 0.06, 0.19)):
    box("hips", (x, -0.27, 0.92 - 0.04 * (i % 2)), (0.11, 0.04, 0.12), LEATHER, rot=(-4, 0, 6 * (i - 1.5)))
# a ragged hood draped from the back of the cage over the shoulders
box("head", (0, 0.2, 2.86), (0.6, 0.07, 0.42), CLOTH, rot=(14, 0, 0), taper=1.4)
for i, x in enumerate((-0.22, -0.07, 0.08, 0.23)):
    box("head", (x, 0.26, 2.6 - 0.05 * (i % 2)), (0.13, 0.05, 0.18), CLOTH, rot=(18, 0, 5 * (i - 1.5)))

# --- the hood: an iron cage round a dark head, ember eyes inside
ball("head", (0, -0.06, 3.0), 0.21, (0.05, 0.04, 0.04), scale=(1, 1, 1.15))
for i in range(10):
    a = math.tau * i / 10
    p = Vector((math.cos(a) * 0.26, -0.06 + math.sin(a) * 0.26, 3.0))
    box("head", tuple(p), (0.035, 0.035, 0.5), IRON_C, mat=IRON, bevel=False)
for z in (2.78, 3.0, 3.24):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=False, segments=10, radius1=0.285, radius2=0.285, depth=0.035)
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=(0, -0.06, z))
    finish(bm, "head", IRON_L, IRON)
box("head", (0, -0.06, 3.27), (0.4, 0.4, 0.05), IRON_C, mat=IRON)
box("head", (0, -0.06, 3.38), (0.06, 0.06, 0.2), IRON_C, mat=IRON)           # the spike on top
ball("head", (0.08, -0.25, 3.03), 0.035, EMBER, mat=GLOW)
ball("head", (-0.08, -0.25, 3.03), 0.035, EMBER, mat=GLOW)

for s, sx in (("L", 1), ("R", -1)):
    X = lambda v: (v[0] * sx, v[1], v[2])
    # a heavy iron pauldron on the shoulder, bare arms bound in leather
    box(f"shoulder.{s}", X((0.5, 0, 2.72)), (0.38, 0.44, 0.2), IRON_C, rot=(0, -18 * sx, 0), mat=IRON)
    box(f"shoulder.{s}", X((0.56, 0, 2.6)), (0.3, 0.4, 0.08), IRON_L, rot=(0, -30 * sx, 0), mat=IRON)
    seg(f"upper_arm.{s}", X((0.46, 0, 2.62)), X((0.54, 0, 2.12)), 0.19, SKIN, taper=0.82)
    ball(f"upper_arm.{s}", X((0.54, 0, 2.1)), 0.15, SKIN_D)
    seg(f"forearm.{s}", X((0.54, 0, 2.08)), X((0.57, -0.05, 1.62)), 0.17, LEATHER, taper=0.8)
    for k in range(3):                                                          # bandage wraps
        z = 2.0 - k * 0.12
        seg(f"forearm.{s}", X((0.545 + k * 0.006, -0.012 * k, z)), X((0.548 + k * 0.006, -0.012 * k - 0.004, z - 0.035)), 0.172 - k * 0.01, (0.62, 0.56, 0.46))
    seg(f"forearm.{s}", X((0.565, -0.045, 1.72)), X((0.57, -0.05, 1.63)), 0.16, IRON_C, mat=IRON)   # a shackle
    for k in range(3):                                                          # its broken chain
        box(f"forearm.{s}", X((0.66, -0.05, 1.62 - k * 0.09)), (0.04, 0.025, 0.08), IRON_L, rot=(0, 0, 25 * (k % 2)), mat=IRON)
    box(f"hand.{s}", X((0.57, -0.07, 1.5)), (0.2, 0.22, 0.24), SKIN_D)
    # legs under the skirt: wrapped thighs, iron-shod boots
    seg(f"thigh.{s}", X((0.21, 0, 1.6)), X((0.23, 0, 0.92)), 0.21, LEATHER, taper=0.8)
    ball(f"thigh.{s}", X((0.23, -0.03, 0.9)), 0.12, IRON_C, mat=IRON)
    seg(f"shin.{s}", X((0.23, 0, 0.88)), X((0.23, 0.03, 0.18)), 0.17, LEATHER, taper=0.85)
    box(f"foot.{s}", X((0.23, -0.08, 0.08)), (0.26, 0.46, 0.18), IRON_C, mat=IRON)
    box(f"foot.{s}", X((0.23, -0.32, 0.06)), (0.2, 0.08, 0.1), IRON_L, mat=IRON, taper=0.6)          # toe cap
    seg(f"shin.{s}", X((0.23, 0.0, 0.42)), X((0.23, 0.01, 0.2)), 0.16, IRON_C, mat=IRON)              # boot cuff

# --- the axe: a long haft and a crescent blade, on the "axe" bone
seg("axe", GRIP - AXE_DIR * 0.25, GRIP + AXE_DIR * 1.95, 0.045, WOOD, sides=6)
blade("axe", GRIP, AXE_DIR, STEEL)

bpy.ops.object.select_all(action="DESELECT")
for ob in parts:
    ob.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.join()
body = bpy.context.active_object
body.name = body.data.name = "Executioner"
body.parent = arm
mod = body.modifiers.new("Armature", "ARMATURE")
mod.object = arm

# ---------------------------------------------------------------- posing
# Rotations in ARMATURE axes relative to the parent's posed frame (front is -Y):
#   X: upward bones pitch forward with +; hanging limbs swing forward with -
#   Y: left limbs raise sideways with -, right limbs with +
#   Z: + turns the torso to its own left
# "scale" (the axe bone only) hides the axe in the hand during the chain spin.
SCALED = {"axe"}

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
        if pb.name in SCALED:
            s = spec.get("scale", 1.0)
            pb.scale = (s, s, s)
            pb.keyframe_insert("scale", frame=frame)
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

# a slouched, heavy stance: head low, the axe hanging from the right hand
BASE = merge(mirror({
    "hips": {"loc": (0, 0, -0.09)},
    "spine": {"rot": (9, 0, 0)}, "chest": {"rot": (13, 0, 0)}, "head": {"rot": (-17, 0, 0)},
    "upper_arm.L": {"rot": (-8, -12, 0)}, "forearm.L": {"rot": (-24, 0, 0)},
    "thigh.L": {"rot": (-12, -5, 0)}, "shin.L": {"rot": (19, 0, 0)}, "foot.L": {"rot": (-7, 0, 0)},
}), {"upper_arm.R": {"rot": (-10, 12, 0)}, "forearm.R": {"rot": (-25, 0, 0)}, "hand.R": {"rot": (10, 0, 0)}})

def pose(**bones):
    """BASE with these bones changed (L_/R_ in names become .L/.R)."""
    out = dict(BASE)
    for k, v in bones.items():
        out[k.replace("_L", ".L").replace("_R", ".R")] = v
    return out

# --- idle: breathing, the head turning a little, 4 s
idle_b = pose(hips={"loc": (0, 0, -0.13)}, chest={"rot": (17, 0, 3)}, head={"rot": (-14, 0, 10)},
              upper_arm_L={"rot": (-6, -14, 0)})
idle_c = pose(hips={"loc": (0, 0, -0.07)}, chest={"rot": (11, 0, -3)}, head={"rot": (-20, 0, -10)})
make_action("Idle", [(0, BASE), (40, idle_b), (80, idle_c), (120, BASE)])

# --- walk: a heavy trudge, the axe dragging, 1.2 s loop
def step(lead):
    o = "R" if lead == "L" else "L"
    sg = 1 if lead == "L" else -1
    return merge(BASE, {
        "hips": {"loc": (0, 0, -0.14), "rot": (0, 0, 6 * sg)},
        "chest": {"rot": (10, 0, -6 * sg)}, "head": {"rot": (-12, 0, 4 * sg)},
        f"thigh.{lead}": {"rot": (-28, 0, 0)}, f"shin.{lead}": {"rot": (8, 0, 0)}, f"foot.{lead}": {"rot": (18, 0, 0)},
        f"thigh.{o}": {"rot": (18, 0, 0)}, f"shin.{o}": {"rot": (24, 0, 0)}, f"foot.{o}": {"rot": (-12, 0, 0)},
        "upper_arm.L": {"rot": (14 * sg, -10, 0)},
    })

def passing(stance):
    o = "R" if stance == "L" else "L"
    return merge(BASE, {"hips": {"loc": (0, 0, 0.0)},
                        f"thigh.{stance}": {"rot": (-2, 0, 0)}, f"shin.{stance}": {"rot": (2, 0, 0)},
                        f"thigh.{o}": {"rot": (-26, 0, 0)}, f"shin.{o}": {"rot": (52, 0, 0)}, f"foot.{o}": {"rot": (-18, 0, 0)}})

make_action("Walk", [(0, step("L")), (9, passing("L")), (18, step("R")), (27, passing("R")), (36, step("L"))])

# --- overhead: raises the axe high behind its head, brings it down in front (3 s)
legs_wide = mirror({"thigh.L": {"rot": (-24, -6, 0)}, "shin.L": {"rot": (34, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)}})
oh_dip = pose(hips={"loc": (0, 0, -0.16)}, chest={"rot": (16, 0, 0)},
              upper_arm_R={"rot": (-30, 14, 0)}, forearm_R={"rot": (-50, 0, 0)})
oh_up = merge(BASE, {"hips": {"loc": (0, 0.04, 0.02)}, "spine": {"rot": (-8, 0, 0)}, "chest": {"rot": (-16, 0, 6)},
                     "head": {"rot": (-6, 0, 0)},
                     "upper_arm.R": {"rot": (-165, 8, 0)}, "forearm.R": {"rot": (-55, 0, 0)}, "hand.R": {"rot": (-30, 0, 0)},
                     "upper_arm.L": {"rot": (-150, -20, 0)}, "forearm.L": {"rot": (-60, 0, 0)}})
oh_up2 = merge(oh_up, {"chest": {"rot": (-20, 0, 6)}, "upper_arm.R": {"rot": (-170, 8, 0)}})
oh_hit = merge(BASE, legs_wide, {"hips": {"loc": (0, -0.1, -0.42)}, "spine": {"rot": (18, 0, 0)}, "chest": {"rot": (34, 0, 0)},
                                 "head": {"rot": (-30, 0, 0)},
                                 # (the torso's 52 deg lean swings hanging arms back as far: compensated here)
                                 "upper_arm.R": {"rot": (-100, 4, 0)}, "forearm.R": {"rot": (-6, 0, 0)}, "hand.R": {"rot": (15, 0, 0)},
                                 "upper_arm.L": {"rot": (-100, -10, 0)}, "forearm.L": {"rot": (-20, 0, 0)}})
oh_heave = merge(oh_hit, {"chest": {"rot": (30, 0, 0)}, "hips": {"loc": (0, -0.08, -0.36)}})
make_action("Overhead", [(0, BASE), (10, oh_dip), (32, oh_up), (40, oh_up2, "EXPO", "EASE_IN"), (44, oh_hit),
                         (47, merge(oh_hit, {"chest": {"rot": (31, 0, 0)}})), (68, oh_heave), (90, BASE)])

# --- feint: the same raise and a held pause, then the axe whips round into a sideways sweep
sw_wind = merge(BASE, legs_wide, {"hips": {"loc": (0, 0, -0.32), "rot": (0, 0, -14)}, "spine": {"rot": (4, 0, -18)},
                                  "chest": {"rot": (6, -6, -40)}, "head": {"rot": (-10, 0, 36)},
                                  "upper_arm.R": {"rot": (-50, 80, 0)}, "forearm.R": {"rot": (-20, 0, 0)}, "hand.R": {"rot": (-40, 0, 0)},
                                  "upper_arm.L": {"rot": (-40, -10, 0)}, "forearm.L": {"rot": (-30, 0, 0)}})
# low enough to cut a knight (1.8 m tall) at the chest: hips dropped, the arm angled down
sw_hit = merge(BASE, legs_wide, {"hips": {"loc": (0, -0.05, -0.36), "rot": (0, 0, 14)}, "spine": {"rot": (8, 0, 20)},
                                 "chest": {"rot": (12, 6, 48)}, "head": {"rot": (-10, 0, -40)},
                                 # (the wrist sets the axe's tilt: about +15 holds it level at this arm angle)
                                 "upper_arm.R": {"rot": (-78, 30, 0)}, "forearm.R": {"rot": (-8, 0, 0)}, "hand.R": {"rot": (28, 0, 0)},
                                 "upper_arm.L": {"rot": (20, -15, 0)}, "forearm.L": {"rot": (-25, 0, 0)}})
sw_follow = merge(sw_hit, {"chest": {"rot": (14, 8, 60)}, "upper_arm.R": {"rot": (-74, -10, 0)}, "hand.R": {"rot": (30, 0, 0)}})
make_action("Feint", [(0, BASE), (10, oh_dip), (32, oh_up), (44, oh_up2), (48, sw_wind, "QUAD", "EASE_IN"),
                      (52, sw_hit), (58, sw_follow), (80, BASE), (100, BASE)])

# --- sweep: a wide horizontal swing, right to left (2.4 s)
make_action("Sweep", [(0, BASE), (24, sw_wind), (32, merge(sw_wind, {"chest": {"rot": (6, -7, -46)}}), "CUBIC", "EASE_IN"),
                      (40, sw_hit), (46, sw_follow), (72, BASE)])

# --- kick: a short shove for anyone standing on its toes (1.5 s)
kick_up = pose(hips={"loc": (0, 0.05, 0.0)}, chest={"rot": (-4, 0, 0)},
               thigh_R={"rot": (-70, 4, 0)}, shin_R={"rot": (80, 0, 0)}, foot_R={"rot": (10, 0, 0)},
               thigh_L={"rot": (-6, -4, 0)}, shin_L={"rot": (10, 0, 0)})
kick_out = pose(hips={"loc": (0, 0.08, -0.04)}, chest={"rot": (-10, 0, 0)},
                thigh_R={"rot": (-80, 4, 0)}, shin_R={"rot": (8, 0, 0)}, foot_R={"rot": (-20, 0, 0)},
                thigh_L={"rot": (4, -4, 0)}, shin_L={"rot": (16, 0, 0)})
make_action("Kick", [(0, BASE), (8, kick_up), (13, kick_out, "QUAD", "EASE_OUT"), (17, kick_out), (30, kick_up), (45, BASE)])

# --- poise break: reels, drops to one knee (frames 16-100 are the critical-hit window), rises
st_reel = pose(hips={"loc": (0, 0.12, -0.06)}, spine={"rot": (-8, 0, 0)}, chest={"rot": (-16, 0, 0)}, head={"rot": (10, 0, 0)},
               upper_arm_L={"rot": (-20, -35, 0)})
kneel = merge(BASE, {"hips": {"loc": (0, 0.05, -0.62)}, "spine": {"rot": (22, 0, 0)}, "chest": {"rot": (24, 0, 0)},
                     "head": {"rot": (10, 0, 0)},
                     "thigh.L": {"rot": (-84, -4, 0)}, "shin.L": {"rot": (86, 0, 0)}, "foot.L": {"rot": (-2, 0, 0)},
                     "thigh.R": {"rot": (6, 4, 0)}, "shin.R": {"rot": (90, 0, 0)}, "foot.R": {"rot": (-55, 0, 0)},
                     "upper_arm.L": {"rot": (-40, -10, 0)}, "forearm.L": {"rot": (-20, 0, 0)},
                     "upper_arm.R": {"rot": (-30, 12, 0)}, "forearm.R": {"rot": (-30, 0, 0)}})
kneel_b = merge(kneel, {"hips": {"loc": (0, 0.05, -0.58)}, "chest": {"rot": (20, 0, 0)}})
rise = merge(BASE, legs_wide, {"hips": {"loc": (0, 0.03, -0.3)}, "spine": {"rot": (14, 0, 0)}, "chest": {"rot": (16, 0, 0)}})
make_action("Stagger", [(0, BASE), (6, st_reel), (16, kneel, "BOUNCE", "EASE_OUT"), (40, kneel_b), (64, kneel),
                        (88, kneel_b), (100, kneel), (114, rise), (126, BASE)])

# --- chain spin (phase two): throws the axe out on its chain and whirls it round itself.
# The axe in its hand vanishes from f20 to f110 (the game swings a thrown one on a chain).
spin_brace = merge(BASE, legs_wide, {"hips": {"loc": (0, 0, -0.2)}, "chest": {"rot": (-6, 0, -30)},
                                     "upper_arm.R": {"rot": (-60, 70, 0)}, "forearm.R": {"rot": (-30, 0, 0)},
                                     "upper_arm.L": {"rot": (-60, -10, -30)}, "forearm.L": {"rot": (-60, 0, 0)}})
spin_pull = merge(BASE, legs_wide, {"hips": {"loc": (0, 0.08, -0.24)}, "spine": {"rot": (-10, 0, 0)}, "chest": {"rot": (-12, 0, 0)},
                                    "head": {"rot": (-14, 0, 0)},
                                    "upper_arm.R": {"rot": (-62, 10, 0)}, "forearm.R": {"rot": (-10, 0, 0)}, "hand.R": {"rot": (0, 0, 0)},
                                    "upper_arm.L": {"rot": (-62, -10, 0)}, "forearm.L": {"rot": (-10, 0, 0)},
                                    "axe": {"scale": 0.001}})
spin_pull2 = merge(spin_pull, {"chest": {"rot": (-14, 0, 4)}, "hips": {"loc": (0, 0.1, -0.26)}})
make_action("ChainSpin", [(0, BASE), (14, spin_brace), (19, merge(spin_brace, {"axe": {"scale": 1.0}})),
                          (20, spin_pull, "CONSTANT"), (40, spin_pull2), (60, spin_pull), (80, spin_pull2),
                          (100, spin_pull), (110, spin_pull2, "CONSTANT"), (111, merge(spin_brace, {"axe": {"scale": 1.0}})),
                          (130, BASE)])

# --- roar (phase two): drives the chain's stake into the floor, then rears back with the axe high
roar_stab = merge(BASE, legs_wide, {"hips": {"loc": (0, -0.06, -0.4)}, "spine": {"rot": (18, 0, 0)}, "chest": {"rot": (30, 0, 0)},
                                    "upper_arm.L": {"rot": (-70, -10, 0)}, "forearm.L": {"rot": (-10, 0, 0)}})
roar_up = merge(BASE, {"spine": {"rot": (-10, 0, 0)}, "chest": {"rot": (-20, 0, 0)}, "head": {"rot": (-30, 0, 0)},
                       "upper_arm.R": {"rot": (-170, 20, 0)}, "forearm.R": {"rot": (-10, 0, 0)},
                       "upper_arm.L": {"rot": (-40, -70, 0)}, "forearm.L": {"rot": (-10, 0, 0)}})
roar_shake = merge(roar_up, {"chest": {"rot": (-17, 3, 0)}, "head": {"rot": (-26, 0, 5)}})
make_action("Roar", [(0, BASE), (12, roar_stab), (30, roar_up, "BACK", "EASE_OUT"), (38, roar_shake), (46, roar_up),
                     (54, roar_shake), (62, roar_up), (75, BASE)])

# --- death: staggers, drops to its knees, topples forward (held at the end)
d_knees = merge(BASE, {"hips": {"loc": (0, 0, -0.7)}, "spine": {"rot": (14, 0, 0)}, "chest": {"rot": (16, 0, 0)}, "head": {"rot": (20, 0, 0)},
                       "thigh.L": {"rot": (-10, -4, 0)}, "shin.L": {"rot": (95, 0, 0)}, "foot.L": {"rot": (-40, 0, 0)},
                       "thigh.R": {"rot": (-8, 4, 0)}, "shin.R": {"rot": (95, 0, 0)}, "foot.R": {"rot": (-40, 0, 0)},
                       "upper_arm.R": {"rot": (-6, 14, 0)}, "upper_arm.L": {"rot": (-6, -14, 0)}})
d_down = merge(d_knees, {"hips": {"loc": (0, -0.6, -1.2), "rot": (70, 0, 0)}, "spine": {"rot": (6, 0, 0)},
                         "chest": {"rot": (4, 0, 0)}, "head": {"rot": (-14, 0, 18)},
                         "upper_arm.R": {"rot": (-120, 30, 0)}, "upper_arm.L": {"rot": (-130, -25, 0)}})
make_action("Death", [(0, BASE), (8, st_reel), (22, d_knees, "BOUNCE", "EASE_OUT"), (40, d_down, "BOUNCE", "EASE_OUT"),
                      (60, d_down)])

# --- flinch (a heavy blow between its attacks): reels away from the side it was struck on, recovers (26 f).
# "FlinchR" is struck from its right: the right shoulder is driven back, so the torso turns to its right.
def flinch_keys(s):
    reel = merge(BASE, {"hips": {"loc": (0.1 * s, 0.14, -0.14)}, "spine": {"rot": (4, 0, -10 * s)},
                        "chest": {"rot": (6, 0, -24 * s)}, "head": {"rot": (-8, 0, -18 * s)},
                        "upper_arm.L": {"rot": (-30 if s > 0 else 10, -28, 0)}})
    settle = merge(reel, {"chest": {"rot": (10, 0, -15 * s)}, "hips": {"loc": (0.06 * s, 0.1, -0.12)}})
    return [(0, BASE, "QUAD", "EASE_OUT"), (5, reel), (11, settle), (26, BASE)]
make_action("FlinchR", flinch_keys(1))
make_action("FlinchL", flinch_keys(-1))

arm.animation_data.action = bpy.data.actions["Idle"]

# ---------------------------------------------------------------- export
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
body.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "executioner.glb"), export_format="GLB", use_selection=True,
                          export_animation_mode="ACTIONS", export_apply=False, export_yup=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "executioner.blend"))
print("BONES", len(arm_data.bones), "VERTS", len(body.data.vertices),
      "TRIS", sum(len(p.vertices) - 2 for p in body.data.polygons))
print("ACTIONS", [(a.name, tuple(a.frame_range)) for a in bpy.data.actions])
