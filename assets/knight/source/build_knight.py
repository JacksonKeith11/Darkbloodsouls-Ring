"""Build the rigged, animated player knight in Blender (run headless).

blender -b -P build_knight.py -- OUT_DIR

Same approach as the golem: low-poly armour pieces, each rigidly bound to one bone.
Faces -Y (Blender front), Z up, left = +X. Extra bones: "sword" (child of hand.R, the
weapon grip, pointing along the weapon) and "flask" (child of hand.L, scaled to nothing
except while drinking). Weapons are separate models (assets/weapons) that the game hangs
on the "sword" bone; set PREVIEW_WEAPON=<form> to put one in the hand of the saved .blend.
Two-handed poses place the left hand on the haft with a small IK solve ("_ik_left").
A cape hangs from the chest on a chain of three bones (cape.1-3), the one part with blended
weights; the actions leave it at rest and the game swings it with a spring-bone simulation.

Animation timings match the defaults in scripts/player.gd (30 fps).
"""
import bpy, bmesh, math, sys, os
from mathutils import Vector, Euler, Matrix

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp/knight"
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30

# ---------------------------------------------------------------- skeleton
SWORD_DIR = Vector((0, -0.92, -0.32)).normalized()
GRIP = Vector((-0.27, -0.06, 0.915))
BONES = {
    "root":  ((0, 0, 0),       (0, 0, 0.3),      None),
    "hips":  ((0, 0, 0.95),    (0, 0, 1.1),      "root"),
    "spine": ((0, 0, 1.1),     (0, 0, 1.35),     "hips"),
    "chest": ((0, 0, 1.35),    (0, 0, 1.6),      "spine"),
    "head":  ((0, 0, 1.6),     (0, 0, 1.9),      "chest"),
    "sword": (tuple(GRIP), tuple(GRIP + SWORD_DIR * 0.95), "hand.R"),
    # the off-hand grip, mirrored: dual-wielded forms (the Twin Fangs) hang their second blade here
    "sword.L": ((-GRIP.x, GRIP.y, GRIP.z), (-GRIP.x, GRIP.y + SWORD_DIR.y * 0.95, GRIP.z + SWORD_DIR.z * 0.95), "hand.L"),
    "flask": ((0.27, -0.1, 0.9), (0.27, -0.1, 1.0), "hand.L"),
    # the cape: three links down the back, angled slightly away from the legs
    "cape.1": ((0, 0.135, 1.56), (0, 0.165, 1.28), "chest"),
    "cape.2": ((0, 0.165, 1.28), (0, 0.205, 1.0), "cape.1"),
    "cape.3": ((0, 0.205, 1.0), (0, 0.245, 0.72), "cape.2"),
}
SIDE = {
    "shoulder":  ((0.08, 0, 1.52),  (0.2, 0, 1.52),      "chest"),
    "upper_arm": ((0.2, 0, 1.49),   (0.25, 0, 1.22),     "shoulder"),
    "forearm":   ((0.25, 0, 1.22),  (0.27, -0.03, 0.97), "upper_arm"),
    "hand":      ((0.27, -0.03, 0.97), (0.27, -0.05, 0.86), "forearm"),
    "thigh":     ((0.1, 0, 0.94),   (0.11, 0, 0.52),     "hips"),
    "shin":      ((0.11, 0, 0.52),  (0.11, 0.02, 0.1),   "thigh"),
    "foot":      ((0.11, 0.02, 0.1), (0.11, -0.15, 0.03), "shin"),
}
for n, (h, t, p) in SIDE.items():
    for s, sx in (("L", 1), ("R", -1)):
        par = p if p in ("chest", "hips") else f"{p}.{s}"
        BONES[f"{n}.{s}"] = ((h[0] * sx, h[1], h[2]), (t[0] * sx, t[1], t[2]), par)

arm_data = bpy.data.armatures.new("KnightRig")
arm = bpy.data.objects.new("KnightRig", arm_data)
scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
order = ["root", "hips", "spine", "chest", "head"] + [k for k in BONES if "." in k] + ["sword", "flask"]
for name in order:
    h, t, p = BONES[name]
    eb = arm_data.edit_bones.new(name)
    eb.head, eb.tail = Vector(h), Vector(t)
    eb.roll = 0
for name in order:
    p = BONES[name][2]
    if p:
        arm_data.edit_bones[name].parent = arm_data.edit_bones[p]
bpy.ops.object.mode_set(mode="OBJECT")

# ---------------------------------------------------------------- materials
def material(name, emit=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    ca = nt.nodes.new("ShaderNodeVertexColor")
    ca.layer_name = "Col"
    nt.links.new(ca.outputs["Color"], bsdf.inputs["Base Color"])
    if emit:
        bsdf.inputs["Emission Color"].default_value = emit
        bsdf.inputs["Emission Strength"].default_value = 5.0
        bsdf.inputs["Roughness"].default_value = 0.3
    else:
        bsdf.inputs["Roughness"].default_value = 0.55
        bsdf.inputs["Metallic"].default_value = 0.3
    return m

ARMOUR = material("Armour")
GLOWM = material("FlaskGlow", emit=(1.0, 0.5, 0.12, 1))
CLOTHM = material("Cloth")
CLOTHM.use_backface_culling = False  # exported double-sided: the cape is a single sheet
CLOTHM.node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value = 0.0
CLOTHM.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.9

STEEL = (0.60, 0.62, 0.66)
STEEL_D = (0.36, 0.38, 0.42)
CLOTH = (0.48, 0.08, 0.07)
CLOTH_D = (0.26, 0.05, 0.05)
LEATHER = (0.26, 0.17, 0.11)
GOLD = (0.78, 0.6, 0.24)
DARK = (0.04, 0.04, 0.05)
WOOD = (0.38, 0.25, 0.14)
BLADE = (0.84, 0.86, 0.9)
FLASK = (1.0, 0.55, 0.15)

parts = []

def finish(bm, bone, color, mat=ARMOUR, smooth=False):
    me = bpy.data.meshes.new(f"p_{bone}")
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = smooth
    me.materials.append(mat)
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    c = Vector(color)
    for poly in me.polygons:
        shade = 0.82 + 0.18 * max(-1.0, min(1.0, poly.normal.z))
        for li in poly.loop_indices:
            col.data[li].color = (c.x * shade, c.y * shade, c.z * shade, 1)
    ob = bpy.data.objects.new(me.name, me)
    scene.collection.objects.link(ob)
    vg = ob.vertex_groups.new(name=bone)
    vg.add(list(range(len(me.vertices))), 1.0, "REPLACE")
    parts.append(ob)

def box(bone, center, size, color, rot=(0, 0, 0), taper=1.0, taper_bottom=1.0, bevel=True):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        k = taper if v.co.z > 0 else taper_bottom
        v.co = Vector((v.co.x * size[0] * k, v.co.y * size[1] * k, v.co.z * size[2]))
    if bevel:
        # a small chamfer on every edge catches the light like a rolled plate edge
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(0.012, min(size) * 0.18), segments=1,
                        affect="EDGES", clamp_overlap=True)
    bmesh.ops.rotate(bm, verts=bm.verts[:], cent=(0, 0, 0),
                     matrix=Euler([math.radians(a) for a in rot]).to_matrix())
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(center))
    finish(bm, bone, color)

def _align(bm, a, b):
    a, b = Vector(a), Vector(b)
    d = b - a
    q = d.normalized().to_track_quat("Z", "Y")
    bmesh.ops.rotate(bm, verts=bm.verts[:], cent=(0, 0, 0), matrix=q.to_matrix())
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=(a + b) / 2)

def seg(bone, a, b, r, color, sides=8, taper=1.0, mat=ARMOUR):
    """Cylinder from a to b."""
    length = (Vector(b) - Vector(a)).length
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=r, radius2=r * taper, depth=length)
    _align(bm, a, b)
    finish(bm, bone, color, mat)

def slab(bone, a, b, w, t, color):
    """Flat bar from a to b, w wide (across X) and t thick."""
    length = (Vector(b) - Vector(a)).length
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * w, v.co.y * t, v.co.z * length))
    _align(bm, a, b)
    finish(bm, bone, color)

def ball(bone, c, r, color, scale=(1, 1, 1), subdiv=1, mat=ARMOUR):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=r)
    for v in bm.verts:
        v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2]))
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(c))
    finish(bm, bone, color, mat)

# torso
box("hips", (0, 0, 0.97), (0.34, 0.22, 0.08), LEATHER)
box("hips", (0, -0.112, 0.97), (0.06, 0.012, 0.05), GOLD)
box("hips", (0, 0, 0.89), (0.36, 0.25, 0.1), STEEL_D, taper=1.0, taper_bottom=1.12)
box("hips", (0, -0.15, 0.79), (0.14, 0.02, 0.24), CLOTH, rot=(-6, 0, 0))
box("spine", (0, 0, 1.2), (0.3, 0.2, 0.2), STEEL_D, taper=1.12)
# faulds: overlapping bands round the waist
box("spine", (0, -0.004, 1.255), (0.345, 0.235, 0.045), STEEL)
box("spine", (0, -0.004, 1.19), (0.335, 0.228, 0.045), STEEL)
box("spine", (0, -0.004, 1.125), (0.325, 0.222, 0.045), STEEL)
box("chest", (0, -0.005, 1.45), (0.4, 0.26, 0.28), STEEL, taper=1.1, taper_bottom=0.92)
box("chest", (0, -0.142, 1.37), (0.2, 0.02, 0.24), CLOTH)
box("chest", (0, -0.155, 1.41), (0.07, 0.01, 0.09), GOLD)
seg("chest", (0, 0, 1.57), (0, 0, 1.65), 0.09, STEEL_D)
# helm
seg("head", (0, 0, 1.64), (0, 0, 1.88), 0.12, STEEL, taper=0.94)
ball("head", (0, 0, 1.88), 0.113, STEEL, scale=(1, 1, 0.7))
box("head", (0, -0.112, 1.79), (0.16, 0.02, 0.024), DARK)
box("head", (0, -0.115, 1.73), (0.02, 0.015, 0.08), DARK)
# helm details: a gold band, a brow ridge over the slit, and a swept-back crest
seg("head", (0, 0, 1.655), (0, 0, 1.68), 0.127, GOLD)
box("head", (0, -0.118, 1.815), (0.2, 0.024, 0.026), STEEL)
box("head", (0, 0.0, 1.985), (0.03, 0.16, 0.07), CLOTH)
box("head", (0, 0.1, 1.955), (0.028, 0.1, 0.07), CLOTH, rot=(-28, 0, 0))
box("head", (0, 0.16, 1.9), (0.024, 0.07, 0.06), CLOTH_D, rot=(-55, 0, 0))
# belt pouch and a scabbard-like tasset at the back
box("hips", (0.16, -0.06, 0.95), (0.07, 0.05, 0.075), LEATHER)
box("hips", (0, 0.13, 0.84), (0.22, 0.03, 0.14), STEEL_D, rot=(8, 0, 0))

# --- the silhouette pass: a hunter's high collar, a gorget, a keel and sash on the breastplate,
# a fuller plume, a bevor and cheek plates on the helm, vials on the belt, and gold trim
seg("chest", (0, 0, 1.575), (0, 0, 1.625), 0.135, STEEL)                       # gorget
seg("chest", (0, 0, 1.6), (0, 0, 1.612), 0.14, GOLD)
box("chest", (0, 0.1, 1.68), (0.34, 0.03, 0.17), LEATHER, rot=(-14, 0, 0), taper=1.25)  # high collar
for sx in (1, -1):
    box("chest", (0.16 * sx, 0.03, 1.68), (0.03, 0.15, 0.15), LEATHER, rot=(-8, 0, -28 * sx), taper=1.15)
box("chest", (0, -0.152, 1.47), (0.035, 0.03, 0.2), STEEL, taper=0.6)          # keel
box("chest", (0.03, -0.147, 1.42), (0.055, 0.014, 0.44), LEATHER, rot=(0, 0, -34))  # sash
box("chest", (-0.06, -0.156, 1.36), (0.05, 0.012, 0.045), GOLD, rot=(0, 0, -34))   # its buckle
for x in (-0.105, 0.105):                                                          # tabard trim
    box("chest", (x, -0.149, 1.37), (0.012, 0.012, 0.24), GOLD)
box("hips", (0, -0.163, 0.66), (0.15, 0.012, 0.016), GOLD, rot=(-6, 0, 0))         # tabard hem
box("hips", (0.11, -0.1, 0.88), (0.036, 0.036, 0.09), (0.55, 0.08, 0.07))         # blood vials
box("hips", (0.06, -0.12, 0.885), (0.036, 0.036, 0.09), (0.55, 0.08, 0.07))
box("hips", (0.085, -0.11, 0.935), (0.1, 0.05, 0.02), LEATHER)
box("head", (0, -0.112, 1.685), (0.17, 0.06, 0.09), STEEL, rot=(12, 0, 0), taper_bottom=0.55)  # bevor
for sx in (1, -1):
    box("head", (0.105 * sx, -0.06, 1.73), (0.03, 0.1, 0.1), STEEL_D, rot=(0, 0, 12 * sx))      # cheek plates
for i, x in enumerate((-0.035, -0.012, 0.012, 0.035)):                                        # breaths
    box("head", (x - 0.03, -0.128, 1.7), (0.008, 0.01, 0.03), DARK)
box("head", (0.0, 0.05, 2.02), (0.026, 0.12, 0.05), CLOTH, rot=(-12, 0, 0))     # plume: a taller fan
box("head", (0.0, 0.185, 1.84), (0.022, 0.1, 0.05), CLOTH_D, rot=(-66, 0, 0))
box("head", (0.0, 0.205, 1.765), (0.02, 0.09, 0.045), CLOTH_D, rot=(-80, 0, 0))

for s, sx in (("L", 1), ("R", -1)):
    X = lambda v: (v[0] * sx, v[1], v[2])
    # pauldron: a dome and two overlapping lames, the lower one trimmed in gold
    ball(f"shoulder.{s}", X((0.22, 0, 1.535)), 0.115, STEEL, scale=(1.08, 1.05, 0.78))
    box(f"shoulder.{s}", X((0.275, 0, 1.465)), (0.11, 0.21, 0.03), STEEL, rot=(0, -28 * sx, 0))
    box(f"shoulder.{s}", X((0.3, 0, 1.425)), (0.09, 0.19, 0.028), GOLD, rot=(0, -38 * sx, 0))
    box(f"shoulder.{s}", X((0.315, 0, 1.39)), (0.07, 0.17, 0.024), STEEL_D, rot=(0, -48 * sx, 0))
    box(f"shoulder.{s}", X((0.2, 0, 1.63)), (0.1, 0.03, 0.05), STEEL, rot=(0, -20 * sx, 0))   # raised ridge
    seg(f"upper_arm.{s}", X((0.21, 0, 1.47)), X((0.245, 0, 1.25)), 0.064, STEEL_D)
    # elbow: a couter with a fan plate behind
    ball(f"upper_arm.{s}", X((0.25, 0.0, 1.22)), 0.064, STEEL)
    box(f"forearm.{s}", X((0.254, 0.05, 1.215)), (0.07, 0.035, 0.085), STEEL, taper=0.7)
    seg(f"forearm.{s}", X((0.25, 0, 1.2)), X((0.268, -0.028, 0.99)), 0.063, STEEL, taper=0.86)
    # gauntlet: a flared cuff, the hand, a knuckle ridge
    seg(f"forearm.{s}", X((0.265, -0.024, 1.035)), X((0.27, -0.03, 0.965)), 0.06, STEEL_D, taper=1.22)
    box(f"hand.{s}", X((0.27, -0.045, 0.915)), (0.08, 0.09, 0.1), STEEL_D)
    box(f"hand.{s}", X((0.27, -0.088, 0.9)), (0.084, 0.02, 0.035), STEEL)
    box(f"hand.{s}", X((0.27, -0.06, 0.855)), (0.075, 0.07, 0.03), STEEL, taper=0.85)  # finger lames
    # a coat panel down the outside of the thigh
    box(f"thigh.{s}", X((0.165, 0.03, 0.72)), (0.03, 0.2, 0.34), CLOTH_D, rot=(4, 0, -5 * sx), taper=0.9, taper_bottom=1.2)
    # tassets over the top of the thigh, then the cuisse
    box(f"thigh.{s}", X((0.12, -0.05, 0.86)), (0.15, 0.03, 0.13), STEEL_D, rot=(-10, 0, -8 * sx))
    box(f"thigh.{s}", X((0.125, -0.065, 0.775)), (0.135, 0.028, 0.1), STEEL, rot=(-12, 0, -8 * sx))
    seg(f"thigh.{s}", X((0.1, 0, 0.92)), X((0.11, 0, 0.56)), 0.086, STEEL, taper=0.82)
    # knee: a cop with a point that juts forward
    ball(f"thigh.{s}", X((0.11, -0.035, 0.52)), 0.06, STEEL)
    box(f"shin.{s}", X((0.11, -0.075, 0.505)), (0.075, 0.03, 0.075), STEEL, taper_bottom=0.55)
    # greave with a ridge down the front
    seg(f"shin.{s}", X((0.11, 0, 0.5)), X((0.11, 0.02, 0.12)), 0.073, STEEL, taper=0.8)
    slab(f"shin.{s}", X((0.11, -0.06, 0.45)), X((0.11, -0.045, 0.17)), 0.018, 0.02, STEEL_D)
    # sabaton: the foot and a pointed toe cap
    box(f"foot.{s}", X((0.11, -0.01, 0.045)), (0.1, 0.17, 0.09), STEEL_D)
    box(f"foot.{s}", X((0.11, -0.135, 0.035)), (0.088, 0.11, 0.065), STEEL, taper=0.75)

# the cape: one curved sheet from the shoulders to the knees, blended down the cape bones
def cape():
    rows, cols = 10, 7
    top, bottom = 1.56, 0.7
    bm = bmesh.new()
    grid = []
    for r in range(rows):
        z = top + (bottom - top) * r / (rows - 1)
        t = r / (rows - 1)
        half = 0.17 + 0.07 * t
        row = []
        for c in range(cols):
            u = c / (cols - 1) * 2 - 1
            x = u * half
            # wraps round the back, hangs a little further out as it goes down
            y = 0.13 + 0.12 * t + 0.035 * (1 - u * u) - 0.02 * u * u
            row.append(bm.verts.new((x, y, z)))
        grid.append(row)
    for r in range(rows - 1):
        for c in range(cols - 1):
            bm.faces.new((grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]))
    # a ragged hem
    for c, v in enumerate(grid[-1]):
        v.co.z += (0.05 if c % 2 else -0.02)
    me = bpy.data.meshes.new("p_cape")
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = True
    me.materials.append(CLOTHM)
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for poly in me.polygons:
        for li in poly.loop_indices:
            z = me.vertices[me.loops[li].vertex_index].co.z
            k = 0.7 + 0.3 * (z - bottom) / (top - bottom)  # darker toward the hem
            col.data[li].color = (CLOTH[0] * k, CLOTH[1] * k, CLOTH[2] * k, 1)
    ob = bpy.data.objects.new(me.name, me)
    scene.collection.objects.link(ob)
    groups = [ob.vertex_groups.new(name=f"cape.{i}") for i in (1, 2, 3)]
    link = (top - 0.72) / 3  # each cape bone's length in z
    for v in me.vertices:
        u = (top - v.co.z) / link          # 0 at the collar, 3 at the last bone's tail
        i = min(int(u), 2)
        f = min(u - i, 1.0) if i < 2 else 0.0
        groups[i].add([v.index], 1.0 - f, "REPLACE")
        if f > 0.0:
            groups[i + 1].add([v.index], f, "REPLACE")
    parts.append(ob)
cape()

# flask (hidden by bone scale except while drinking)
ball("flask", (0.27, -0.1, 0.93), 0.045, FLASK, mat=GLOWM)
seg("flask", (0.27, -0.1, 0.965), (0.27, -0.1, 1.01), 0.016, FLASK, sides=6, mat=GLOWM)

bpy.ops.object.select_all(action="DESELECT")
for ob in parts:
    ob.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.join()
knight = bpy.context.active_object
knight.name = knight.data.name = "Knight"
knight.parent = arm
mod = knight.modifiers.new("Armature", "ARMATURE")
mod.object = arm

# ---------------------------------------------------------------- posing
# Same conventions as the golem (armature axes, front is -Y):
#   X rot: upward bones pitch forward with +, hanging limbs swing forward with -
#   Y rot: left limbs raise sideways with -, right limbs with +
#   Z rot: + turns to its own left
# "scale" (flask only) shows or hides the flask.
SCALED = {"flask"}

def mirror(pose):
    out = dict(pose)
    for k, v in pose.items():
        if k.endswith(".L"):
            r = v.get("rot", (0, 0, 0))
            l = v.get("loc", (0, 0, 0))
            out[k[:-2] + ".R"] = {"rot": (r[0], -r[1], -r[2]), "loc": (-l[0], l[1], l[2])}
    return out

def merge(*poses):
    out = {}
    for p in poses:
        out.update(p)
    return out

def flip(pose):
    """Swap left and right (for the second half of a run cycle)."""
    out = {}
    for k, v in pose.items():
        r = v.get("rot", (0, 0, 0))
        l = v.get("loc", (0, 0, 0))
        nk = k[:-2] + (".R" if k.endswith(".L") else ".L") if k[-2:] in (".L", ".R") else k
        out[nk] = {"rot": (r[0], -r[1], -r[2]), "loc": (-l[0], l[1], l[2])}
    return out

def apply_pose(pose, frame, interp=None, easing=None):
    aimed = []
    for pb in arm.pose.bones:
        spec = pose.get(pb.name, {})
        if "world_rot" in spec:
            aimed.append(pb)
        r = [math.radians(a) for a in spec.get("rot", (0, 0, 0))]
        q_arm = Euler(r, "XYZ").to_quaternion()
        R = pb.bone.matrix_local.to_quaternion()
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = R.inverted() @ q_arm @ R
        pb.location = R.inverted() @ Vector(spec.get("loc", (0, 0, 0)))
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        pb.keyframe_insert("location", frame=frame)
        if pb.name in SCALED:
            s = spec.get("scale", 0.001)
            pb.scale = (s, s, s)
            pb.keyframe_insert("scale", frame=frame)
    # "world_rot": the bone's final orientation, as a rotation of its rest orientation in
    # armature axes, whatever its parents are doing (handy for squaring a held object up)
    if aimed:
        bpy.context.view_layer.update()
        for pb in aimed:
            r = [math.radians(a) for a in pose[pb.name]["world_rot"]]
            B_rest = pb.bone.matrix_local
            M = pb.parent.matrix @ pb.parent.bone.matrix_local.inverted() @ B_rest
            target = Euler(r, "XYZ").to_matrix() @ B_rest.to_3x3()
            pb.rotation_quaternion = (M.to_3x3().inverted() @ target).to_quaternion()
            pb.keyframe_insert("rotation_quaternion", frame=frame)
    if "_ik_left" in pose:
        solve_left_hand(pose["_ik_left"], frame)
    if interp:
        for fc in arm.animation_data.action.fcurves:
            for kp in fc.keyframe_points:
                if int(round(kp.co.x)) == frame:
                    kp.interpolation = interp
                    if easing:
                        kp.easing = easing

def aim_bone(pb, direction, frame):
    """Point a bone along `direction` (armature space), whatever its parents are doing."""
    B_rest = pb.bone.matrix_local
    rest_dir = (B_rest.to_3x3() @ Vector((0, 1, 0))).normalized()
    target = rest_dir.rotation_difference(direction.normalized()).to_matrix() @ B_rest.to_3x3()
    M = pb.parent.matrix @ pb.parent.bone.matrix_local.inverted() @ B_rest
    pb.rotation_quaternion = (M.to_3x3().inverted() @ target).to_quaternion()
    pb.keyframe_insert("rotation_quaternion", frame=frame)

def solve_left_hand(offset, frame):
    """Two-bone IK: put the left hand on the weapon, `offset` metres along the grip
    (negative = toward the pommel), elbow out and down."""
    bpy.context.view_layer.update()
    pbs = arm.pose.bones
    grip = pbs["sword"]
    target = grip.head + (grip.tail - grip.head).normalized() * offset
    up, fo = pbs["upper_arm.L"], pbs["forearm.L"]
    a = (up.bone.tail_local - up.bone.head_local).length
    b = (fo.bone.tail_local - fo.bone.head_local).length + 0.04
    S = up.head.copy()
    to = target - S
    d = max(min(to.length, a + b - 1e-3), abs(a - b) + 1e-3)
    u = to.normalized()
    pole = Vector((1.0, 0.3, -1.0))
    v = (pole - u * pole.dot(u)).normalized()
    cos_a = max(-1.0, min(1.0, (a * a + d * d - b * b) / (2 * a * d)))
    E = S + a * (cos_a * u + math.sqrt(1 - cos_a * cos_a) * v)
    aim_bone(up, E - S, frame)
    bpy.context.view_layer.update()
    aim_bone(fo, S + u * d - E, frame)

def make_action(name, keys):
    arm.animation_data_create()
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    for k in keys:
        apply_pose(k[1], k[0], k[2] if len(k) > 2 else None, k[3] if len(k) > 3 else None)
    return act

# ready stance: left foot forward, weapon raised in front, left hand loose
BASE = {  # a low, guarded stance: knees bent, weight forward, blade up, the free hand guarding
    "hips": {"loc": (0, 0, -0.065), "rot": (0, 0, 6)},
    "spine": {"rot": (7, 0, -3)},
    "chest": {"rot": (4, 0, -4)},
    "head": {"rot": (-10, 0, 4)},
    "thigh.L": {"rot": (-24, -7, 0)}, "shin.L": {"rot": (30, 0, 0)}, "foot.L": {"rot": (-6, 0, 0)},
    "thigh.R": {"rot": (10, 7, 0)}, "shin.R": {"rot": (24, 0, 0)}, "foot.R": {"rot": (-30, 0, 0)},
    "upper_arm.R": {"rot": (-20, 10, 0)}, "forearm.R": {"rot": (-52, 0, 0)}, "hand.R": {"rot": (8, 0, 0)},
    "upper_arm.L": {"rot": (-22, -18, 0)}, "forearm.L": {"rot": (-58, 0, 0)},
}
def with_(pose, **bones):
    out = dict(pose)
    for k, v in bones.items():
        out[k.replace("_L", ".L").replace("_R", ".R")] = v
    return out

def past(a, b, k):
    """Pose b carried on past itself, away from a, by k of the a->b move: follow-through."""
    out = dict(b)
    for bone, spec in b.items():
        if bone.startswith("_") or bone in SCALED:
            continue
        sa = a.get(bone, {})
        q = dict(spec)
        for key in ("rot", "loc"):
            va, vb = sa.get(key, (0, 0, 0)), spec.get(key, (0, 0, 0))
            q[key] = tuple(y + (y - x) * k for x, y in zip(va, vb))
        out[bone] = q
    return out

def strike(name, rest, wind_f, wind, hit_f, hit, end_f, follow=0.2, extra=()):
    """An attack: rest -> windup -> hit -> follow-through -> rest. The hit key eases out, so the
    blade carries on past the hit instead of stopping dead.
    The windup -> hit segment is the game's live frames, so its timing decides what the blade
    reaches; it must stay the plain ease-in-out it was when the hit was the last extreme. A
    follow-through key would make Blender's auto handles give the hit key speed (skewing the
    segment like an ease-in, so swings at the edge of reach miss), so the hit key's handles are
    flattened. wind_f and hit_f are the marks the game syncs to (WeaponData.ANIM_MARKS); `extra`
    adds keys (anticipation, holds) without moving them."""
    keys = [(0, rest), (wind_f, wind), (hit_f, hit, "QUAD", "EASE_OUT"),
            (hit_f + 3, past(wind, hit, follow))] + list(extra) + [(end_f, rest)]
    act = make_action(name, sorted(keys, key=lambda k: k[0]))
    for fc in act.fcurves:
        for kp in fc.keyframe_points:
            if int(round(kp.co.x)) == hit_f:
                kp.handle_left_type = kp.handle_right_type = "FREE"
                kp.handle_left.y = kp.handle_right.y = kp.co.y

# --- idle
idle2 = with_(BASE, hips={"loc": (0, 0, -0.085), "rot": (0, 0, 6)}, spine={"rot": (8, 0, -3)}, chest={"rot": (8, 0, -4)},
              head={"rot": (-12, 0, 4)},
              upper_arm_R={"rot": (-23, 11, 0)}, upper_arm_L={"rot": (-25, -19, 0)})
# a slow weight shift and a glance either way, 5 s loop
idle_shift = with_(BASE, spine={"rot": (4, -2, 0)}, chest={"rot": (4, -1.5, 3)}, head={"rot": (-5, 0, 8)},
                   upper_arm_R={"rot": (-13, 9, 0)}, upper_arm_L={"rot": (-9, -12, 0)}, forearm_L={"rot": (-34, 0, 0)})
idle_look = with_(BASE, hips={"loc": (0, 0, -0.035)}, spine={"rot": (4, 1.5, 0)}, chest={"rot": (4, 1, -4)},
                  head={"rot": (-8, 0, -10)})
make_action("Idle", [(0, BASE), (30, idle2), (60, idle_shift), (90, idle2), (120, idle_look), (150, BASE)])

# --- run: 20-frame cycle
def run_contact():  # left foot forward
    return {
        "hips": {"loc": (0, 0, -0.11), "rot": (0, 0, 8)},
        "spine": {"rot": (17, 0, -4)},
        "chest": {"rot": (4, 0, -8)},
        "head": {"rot": (-14, 0, 6)},
        "thigh.L": {"rot": (-38, 0, 0)}, "shin.L": {"rot": (12, 0, 0)}, "foot.L": {"rot": (16, 0, 0)},
        "thigh.R": {"rot": (28, 0, 0)}, "shin.R": {"rot": (42, 0, 0)}, "foot.R": {"rot": (-24, 0, 0)},
        "upper_arm.R": {"rot": (-30, 8, 0)}, "forearm.R": {"rot": (-50, 0, 0)},
        "upper_arm.L": {"rot": (12, -10, 0)}, "forearm.L": {"rot": (-40, 0, 0)},
    }
def run_pass():  # left foot under, right swinging through
    return {
        "hips": {"loc": (0, 0, 0.035), "rot": (0, 3, 0)},
        "spine": {"rot": (14, 0, 0)},
        "chest": {"rot": (3, 0, 0)},
        "head": {"rot": (-10, 0, 0)},
        "thigh.L": {"rot": (2, 0, 0)}, "shin.L": {"rot": (8, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)},
        "thigh.R": {"rot": (-42, 0, 0)}, "shin.R": {"rot": (85, 0, 0)}, "foot.R": {"rot": (-20, 0, 0)},
        "upper_arm.R": {"rot": (-12, 8, 0)}, "forearm.R": {"rot": (-50, 0, 0)},
        "upper_arm.L": {"rot": (-8, -10, 0)}, "forearm.L": {"rot": (-45, 0, 0)},
    }
rc, rp = run_contact(), run_pass()
# the weapon stays in the right hand, so flip only legs and torso
def flip_legs(p):
    f = flip(p)
    for k in ("upper_arm.L", "upper_arm.R", "forearm.L", "forearm.R"):
        f.pop(k, None)
    f["upper_arm.R"] = {"rot": (8, 8, 0)}
    f["forearm.R"] = {"rot": (-45, 0, 0)}
    f["upper_arm.L"] = {"rot": (-30, -10, 0)}
    f["forearm.L"] = {"rot": (-45, 0, 0)}
    return f
make_action("Run", [(0, rc), (5, rp), (10, flip_legs(rc)), (15, flip_legs(rp)), (20, rc)])

# --- roll: forward somersault, 17 frames (game: travel 0.42 s, total 0.56 s)
tuck = {
    "spine": {"rot": (30, 0, 0)}, "chest": {"rot": (22, 0, 0)}, "head": {"rot": (25, 0, 0)},
    "thigh.L": {"rot": (-115, -6, 0)}, "shin.L": {"rot": (135, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)},
    "thigh.R": {"rot": (-115, 6, 0)}, "shin.R": {"rot": (135, 0, 0)}, "foot.R": {"rot": (-10, 0, 0)},
    "upper_arm.R": {"rot": (-50, 10, 0)}, "forearm.R": {"rot": (-70, 0, 0)},
    "upper_arm.L": {"rot": (-50, -10, 0)}, "forearm.L": {"rot": (-80, 0, 0)},
}
crouch = merge(BASE, {"hips": {"loc": (0, -0.1, -0.25)}, "spine": {"rot": (25, 0, 0)}, "chest": {"rot": (15, 0, 0)},
                      "thigh.L": {"rot": (-60, -3, 0)}, "shin.L": {"rot": (80, 0, 0)}, "foot.L": {"rot": (-20, 0, 0)},
                      "thigh.R": {"rot": (-30, 3, 0)}, "shin.R": {"rot": (70, 0, 0)}, "foot.R": {"rot": (-40, 0, 0)}})
def roll_at(angle, drop):
    return merge(tuck, {"hips": {"loc": (0, 0, -drop), "rot": (angle, 0, 0)}})
make_action("Roll", [
    (0, BASE), (2, crouch), (4, roll_at(90, 0.45)), (7, roll_at(180, 0.5)), (10, roll_at(270, 0.78)),
    (12, roll_at(360, 0.62)), (14, merge(crouch, {"hips": {"loc": (0, 0, -0.2)}})), (17, BASE)])

# --- backstep: 11 frames
bs_air = merge(BASE, {"hips": {"loc": (0, 0, 0.04)}, "spine": {"rot": (10, 0, 0)}, "chest": {"rot": (10, 0, 0)},
                      "thigh.L": {"rot": (-30, -3, 0)}, "shin.L": {"rot": (50, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)},
                      "thigh.R": {"rot": (-15, 3, 0)}, "shin.R": {"rot": (45, 0, 0)}, "foot.R": {"rot": (-20, 0, 0)}})
bs_low = merge(BASE, {"hips": {"loc": (0, 0, -0.14)}, "spine": {"rot": (12, 0, 0)},
                      "thigh.L": {"rot": (-35, -3, 0)}, "shin.L": {"rot": (50, 0, 0)}, "foot.L": {"rot": (-15, 0, 0)},
                      "thigh.R": {"rot": (-10, 3, 0)}, "shin.R": {"rot": (40, 0, 0)}, "foot.R": {"rot": (-30, 0, 0)}})
make_action("Backstep", [(0, BASE), (2, bs_low), (6, bs_air), (9, bs_low), (11, BASE)])

lunge_legs = {"hips": {"loc": (0, -0.05, -0.1)},
              "thigh.L": {"rot": (-38, -3, 0)}, "shin.L": {"rot": (46, 0, 0)}, "foot.L": {"rot": (-8, 0, 0)},
              "thigh.R": {"rot": (22, 3, 0)}, "shin.R": {"rot": (16, 0, 0)}, "foot.R": {"rot": (-38, 0, 0)}}

# --- light 1: vertical slash (windup ends f6, blade live to f10, ends f20)
l1_up = merge(BASE, {"spine": {"rot": (-2, 0, -8)}, "chest": {"rot": (-8, 0, -20)}, "head": {"rot": (-4, 0, 18)},
                     "upper_arm.R": {"rot": (-160, 10, 0)}, "forearm.R": {"rot": (-70, 0, 0)}, "hand.R": {"rot": (-10, 0, 0)},
                     "upper_arm.L": {"rot": (-10, -20, 0)}, "forearm.L": {"rot": (-50, 0, 0)}})
l1_down = merge(BASE, lunge_legs, {"spine": {"rot": (10, 0, 6)}, "chest": {"rot": (18, 0, 12)}, "head": {"rot": (-20, 0, -10)},
                                   "upper_arm.R": {"rot": (-55, 5, 0)}, "forearm.R": {"rot": (-10, 0, 0)}, "hand.R": {"rot": (25, 0, 0)},
                                   "upper_arm.L": {"rot": (10, -25, 0)}, "forearm.L": {"rot": (-40, 0, 0)}})
strike("Light1", BASE, 6, l1_up, 10, l1_down, 20)

# --- light 2: horizontal slash right to left (windup f5, live to f8, ends f21)
l2_wind = merge(BASE, {"hips": {"loc": (0, 0, -0.05), "rot": (0, 0, -10)}, "spine": {"rot": (5, 0, -15)},
                       "chest": {"rot": (4, 0, -50)}, "head": {"rot": (-6, 0, 45)},
                       "upper_arm.R": {"rot": (20, 75, 0)}, "forearm.R": {"rot": (-50, 0, 0)}, "hand.R": {"rot": (0, 0, 0)},
                       "upper_arm.L": {"rot": (-40, -10, 0)}, "forearm.L": {"rot": (-50, 0, 0)}})
l2_hit = merge(BASE, lunge_legs, {"hips": {"loc": (0, -0.05, -0.1), "rot": (0, 0, 10)}, "spine": {"rot": (6, 0, 15)},
                                  "chest": {"rot": (6, 0, 45)}, "head": {"rot": (-6, 0, -40)},
                                  "upper_arm.R": {"rot": (-85, 70, 0)}, "forearm.R": {"rot": (-15, 0, 0)},
                                  "upper_arm.L": {"rot": (10, -20, 0)}, "forearm.L": {"rot": (-40, 0, 0)}})
strike("Light2", BASE, 5, l2_wind, 8, l2_hit, 21)

# --- heavy: big overhead smash (windup f14 = charge hold, live to f18, ends f35)
hv_up = merge(BASE, {"hips": {"loc": (0, 0.03, 0.0)}, "spine": {"rot": (-10, 0, -5)}, "chest": {"rot": (-20, 0, -10)},
                     "head": {"rot": (-10, 0, 8)},
                     "upper_arm.R": {"rot": (-172, 5, 0)}, "forearm.R": {"rot": (-10, 0, 0)}, "hand.R": {"rot": (55, 0, 0)},
                     "upper_arm.L": {"rot": (-30, -25, 0)}, "forearm.L": {"rot": (-50, 0, 0)}})
hv_down = merge(BASE, {"hips": {"loc": (0, -0.08, -0.26)}, "spine": {"rot": (20, 0, 4)}, "chest": {"rot": (38, 0, 8)},
                       "head": {"rot": (-40, 0, -4)},
                       "thigh.L": {"rot": (-58, -4, 0)}, "shin.L": {"rot": (72, 0, 0)}, "foot.L": {"rot": (-14, 0, 0)},
                       "thigh.R": {"rot": (30, 4, 0)}, "shin.R": {"rot": (22, 0, 0)}, "foot.R": {"rot": (-52, 0, 0)},
                       "upper_arm.R": {"rot": (-108, 5, 0)}, "forearm.R": {"rot": (-5, 0, 0)}, "hand.R": {"rot": (75, 0, 0)},
                       "upper_arm.L": {"rot": (-20, -30, 0)}, "forearm.L": {"rot": (-30, 0, 0)}})
hv_dip = merge(BASE, {"hips": {"loc": (0, 0.02, -0.08)}, "spine": {"rot": (10, 0, 2)}, "chest": {"rot": (8, 0, 4)},
                     "upper_arm.R": {"rot": (-40, 8, 0)}, "forearm.R": {"rot": (-80, 0, 0)}})
strike("Heavy", BASE, 14, hv_up, 18, hv_down, 35, follow=0.12, extra=[(5, hv_dip), (27, hv_down)])

# --- drink from the flask (33 frames, heal lands at f16)
d_up = merge(BASE, {"upper_arm.L": {"rot": (-55, -10, -30)}, "forearm.L": {"rot": (-115, 0, 0)}, "hand.L": {"rot": (-20, 0, 0)},
                    "flask": {"scale": 1.0}})
d_tilt = merge(d_up, {"head": {"rot": (-28, 0, 0)}, "chest": {"rot": (-8, 0, 0)},
                      "upper_arm.L": {"rot": (-75, -10, -30)}, "forearm.L": {"rot": (-120, 0, 0)}})
# the knees give a little as it drinks deep, and a shake of the head after (heal lands at f16)
d_deep = merge(d_tilt, {"hips": {"loc": (0, 0.02, -0.1)}, "head": {"rot": (-34, 0, 0)}, "chest": {"rot": (-11, 0, 0)},
                        "thigh.L": {"rot": (-30, -7, 0)}, "shin.L": {"rot": (42, 0, 0)}, "thigh.R": {"rot": (4, 7, 0)}, "shin.R": {"rot": (34, 0, 0)}})
d_shake = merge(d_up, {"head": {"rot": (-6, 0, 14)}, "chest": {"rot": (4, 0, 4)}})
make_action("Drink", [(0, BASE), (4, merge(BASE, {"flask": {"scale": 1.0}})), (10, d_up), (14, d_tilt), (18, d_deep), (22, d_tilt),
                      (25, d_shake), (28, merge(d_shake, {"head": {"rot": (-6, 0, -10)}})),
                      (31, merge(BASE, {"flask": {"scale": 1.0}})), (33, BASE)])

# --- hit: recoil (14 frames)
hit = merge(BASE, {"hips": {"loc": (0, 0.06, -0.04)}, "spine": {"rot": (-8, 0, 0)}, "chest": {"rot": (-20, 0, 0)},
                   "head": {"rot": (-18, 0, 0)},
                   "upper_arm.L": {"rot": (-30, -30, 0)}, "upper_arm.R": {"rot": (-20, 30, 0)}})
hit = merge(hit, {"head": {"rot": (-26, 0, 8)}, "chest": {"rot": (-22, 0, 8)}})
# a stumble: the back foot catches the weight, then it leans back into its guard
hit_step = merge(hit, {"hips": {"loc": (0, 0.1, -0.1)}, "spine": {"rot": (-2, 0, 0)}, "chest": {"rot": (-10, 0, 4)},
                       "head": {"rot": (-12, 0, 4)},
                       "thigh.R": {"rot": (24, 7, 0)}, "shin.R": {"rot": (34, 0, 0)}, "foot.R": {"rot": (-30, 0, 0)},
                       "thigh.L": {"rot": (-28, -7, 0)}, "shin.L": {"rot": (40, 0, 0)}})
hit_back = merge(BASE, {"hips": {"loc": (0, 0.03, -0.09)}, "spine": {"rot": (10, 0, 0)}, "chest": {"rot": (9, 0, -2)}, "head": {"rot": (-8, 0, 0)}})
make_action("Hit", [(0, BASE, "QUAD", "EASE_OUT"), (3, hit), (6, hit_step), (9, hit_back), (14, BASE)])

# --- knockdown: blown onto the back, gets up (35 frames)
kd_air = merge(BASE, {"hips": {"loc": (0, 0.15, -0.25), "rot": (-45, 0, 0)}, "chest": {"rot": (-10, 0, 0)},
                      "thigh.L": {"rot": (-45, 0, 0)}, "thigh.R": {"rot": (-35, 0, 0)},
                      "upper_arm.L": {"rot": (-20, -50, 0)}, "upper_arm.R": {"rot": (-20, 50, 0)}})
kd_down = merge(BASE, {"hips": {"loc": (0, 0.35, -0.8), "rot": (-84, 0, 0)}, "spine": {"rot": (4, 0, 0)}, "chest": {"rot": (2, 0, 0)},
                       "head": {"rot": (10, 0, 0)},
                       "thigh.L": {"rot": (-30, -6, 0)}, "shin.L": {"rot": (25, 0, 0)},
                       "thigh.R": {"rot": (-10, 6, 0)}, "shin.R": {"rot": (10, 0, 0)},
                       "upper_arm.L": {"rot": (-30, -45, 0)}, "upper_arm.R": {"rot": (-30, 45, 0)}})
kd_sit = merge(BASE, {"hips": {"loc": (0, 0.15, -0.5), "rot": (-20, 0, 0)}, "spine": {"rot": (20, 0, 0)},
                      "thigh.L": {"rot": (-90, -6, 0)}, "shin.L": {"rot": (110, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)},
                      "thigh.R": {"rot": (-30, 6, 0)}, "shin.R": {"rot": (100, 0, 0)}, "foot.R": {"rot": (-50, 0, 0)}})
# buckles first, lands with a bounce and a settle, then rolls up onto a knee with a hand on the ground
kd_buckle = merge(BASE, {"hips": {"loc": (0, 0.05, -0.12)}, "spine": {"rot": (-10, 0, 0)}, "chest": {"rot": (-22, 0, 0)},
                         "head": {"rot": (-24, 0, 0)}, "thigh.L": {"rot": (-30, -6, 0)}, "shin.L": {"rot": (40, 0, 0)},
                         "upper_arm.L": {"rot": (-40, -40, 0)}, "upper_arm.R": {"rot": (-30, 40, 0)}})
kd_settle = merge(kd_down, {"head": {"rot": (-6, 0, 10)}, "chest": {"rot": (6, 0, 0)}, "thigh.L": {"rot": (-50, -6, 0)}, "shin.L": {"rot": (70, 0, 0)}})
kd_push = merge(kd_sit, {"hips": {"loc": (0, 0.1, -0.56), "rot": (-10, 0, -12)}, "spine": {"rot": (26, 0, 6)},
                         "upper_arm.L": {"rot": (-10, -50, 0)}, "forearm.L": {"rot": (-10, 0, 0)},
                         "upper_arm.R": {"rot": (-30, 30, 0)}})
kd_kneel = merge(BASE, {"hips": {"loc": (0, 0.02, -0.4)}, "spine": {"rot": (20, 0, 0)}, "chest": {"rot": (10, 0, 0)},
                        "head": {"rot": (-16, 0, 0)},
                        "thigh.L": {"rot": (-80, -6, 0)}, "shin.L": {"rot": (85, 0, 0)}, "foot.L": {"rot": (-4, 0, 0)},
                        "thigh.R": {"rot": (8, 6, 0)}, "shin.R": {"rot": (95, 0, 0)}, "foot.R": {"rot": (-50, 0, 0)},
                        "upper_arm.L": {"rot": (-30, -20, 0)}, "forearm.L": {"rot": (-20, 0, 0)}})
make_action("Knockdown", [(0, BASE), (3, kd_buckle), (6, kd_air), (10, kd_down, "BOUNCE", "EASE_OUT"), (15, kd_settle),
                          (22, kd_settle), (26, kd_push), (30, kd_kneel), (35, BASE)])

# --- death: buckles and falls forward (45 frames, held)
dth_knees = merge(BASE, {"hips": {"loc": (0, 0, -0.42)}, "spine": {"rot": (15, 0, 0)}, "chest": {"rot": (15, 0, 0)},
                         "head": {"rot": (20, 0, 0)},
                         "thigh.L": {"rot": (-15, -4, 0)}, "shin.L": {"rot": (95, 0, 0)}, "foot.L": {"rot": (-40, 0, 0)},
                         "thigh.R": {"rot": (-10, 4, 0)}, "shin.R": {"rot": (95, 0, 0)}, "foot.R": {"rot": (-40, 0, 0)},
                         "upper_arm.L": {"rot": (-10, -10, 0)}, "upper_arm.R": {"rot": (-10, 10, 0)}})
dth_down = merge(BASE, {"hips": {"loc": (0, -0.35, -0.78), "rot": (82, 0, 0)}, "spine": {"rot": (4, 0, 0)},
                        "chest": {"rot": (4, 0, 0)}, "head": {"rot": (-10, 0, 20)},
                        "thigh.L": {"rot": (10, -4, 0)}, "shin.L": {"rot": (20, 0, 0)},
                        "thigh.R": {"rot": (5, 4, 0)}, "shin.R": {"rot": (30, 0, 0)},
                        "upper_arm.L": {"rot": (-60, -35, 0)}, "forearm.L": {"rot": (-30, 0, 0)},
                        "upper_arm.R": {"rot": (-40, 40, 0)}, "forearm.R": {"rot": (-20, 0, 0)}})
# it sways on its knees before it goes, and the fall settles with the head turned aside
dth_sway = merge(dth_knees, {"spine": {"rot": (12, 0, 6)}, "chest": {"rot": (10, 0, 10)}, "head": {"rot": (24, 0, -14)},
                             "upper_arm.R": {"rot": (6, 14, 0)}})
dth_rest = merge(dth_down, {"hips": {"loc": (0, -0.37, -0.8), "rot": (84, 0, 0)}, "head": {"rot": (-14, 0, 32)}})
make_action("Death", [(0, BASE), (8, merge(BASE, {"chest": {"rot": (-15, 0, 0)}, "head": {"rot": (-15, 0, 0)}})),
                      (18, dth_knees), (24, dth_sway), (32, dth_down, "BOUNCE", "EASE_OUT"), (38, dth_rest), (45, dth_rest)])

# --- critical: thrust into the core (39 frames, blade sinks in at f13)
cr_draw = merge(BASE, {"spine": {"rot": (0, 0, -10)}, "chest": {"rot": (-5, 0, -25)}, "head": {"rot": (-8, 0, 20)},
                       "upper_arm.R": {"rot": (35, 15, 0)}, "forearm.R": {"rot": (-95, 0, 0)}, "hand.R": {"rot": (40, 0, 0)},
                       "upper_arm.L": {"rot": (-50, -20, 0)}, "forearm.L": {"rot": (-50, 0, 0)}})
cr_stab = merge(BASE, lunge_legs, {"spine": {"rot": (8, 0, 8)}, "chest": {"rot": (12, 0, 15)}, "head": {"rot": (-15, 0, -10)},
                                   "upper_arm.R": {"rot": (-85, 5, 0)}, "forearm.R": {"rot": (-5, 0, 0)}, "hand.R": {"rot": (75, 0, 0)},
                                   "upper_arm.L": {"rot": (10, -25, 0)}, "forearm.L": {"rot": (-40, 0, 0)}})
strike("Critical", BASE, 8, cr_draw, 13, cr_stab, 39, follow=0.1, extra=[(24, cr_stab), (30, cr_draw)])

# ================================================================ trick weapons
# two-handed ready stance: weapon across the body, left hand low on the haft
TWO = merge(BASE, {
    "spine": {"rot": (4, 0, -14)}, "chest": {"rot": (4, 0, -16)}, "head": {"rot": (-6, 0, 28)},
    "upper_arm.R": {"rot": (-30, 18, 0)}, "forearm.R": {"rot": (-60, 0, 0)}, "hand.R": {"rot": (15, 0, 0)},
    "_ik_left": -0.14,
})
two_breath = merge(TWO, {"hips": {"loc": (0, 0, -0.045)}, "chest": {"rot": (6, 0, -16)}})
two_shift = merge(TWO, {"spine": {"rot": (4, -2, -14)}, "chest": {"rot": (5, -1.5, -13)}, "head": {"rot": (-7, 0, 20)}})
make_action("TwoH_Idle", [(0, TWO), (30, two_breath), (60, two_shift), (90, two_breath), (120, TWO)])

def two_run(p):
    q = {k: v for k, v in p.items() if not k.startswith(("upper_arm", "forearm"))}
    q.update({k: TWO[k] for k in ("upper_arm.R", "forearm.R", "hand.R")})
    q["chest"] = {"rot": (6, 0, -16)}
    q["head"] = {"rot": (-10, 0, 24)}
    q["_ik_left"] = -0.14
    return q
make_action("TwoH_Run", [(0, two_run(rc)), (5, two_run(rp)), (10, two_run(flip_legs(rc))),
                         (15, two_run(flip_legs(rp))), (20, two_run(rc))])

# diagonal slash, upper right to lower left (windup f8, live to f12, ends f26)
ts_up = merge(TWO, {"spine": {"rot": (-4, 0, -20)}, "chest": {"rot": (-10, 0, -35)}, "head": {"rot": (-6, 0, 40)},
                    "upper_arm.R": {"rot": (-150, 30, 0)}, "forearm.R": {"rot": (-45, 0, 0)}, "hand.R": {"rot": (-10, 0, 0)}})
ts_dn = merge(TWO, lunge_legs, {"spine": {"rot": (12, 0, 14)}, "chest": {"rot": (24, 0, 30)}, "head": {"rot": (-25, 0, -20)},
                                "upper_arm.R": {"rot": (-55, -15, 0)}, "forearm.R": {"rot": (-10, 0, 0)}, "hand.R": {"rot": (35, 0, 0)}})
strike("TwoH_Slash", TWO, 8, ts_up, 12, ts_dn, 26)

# wide horizontal sweep (windup f8, live to f12, ends f26)
tw_wind = merge(TWO, {"hips": {"loc": (0, 0, -0.06), "rot": (0, 0, -15)}, "spine": {"rot": (4, 0, -22)},
                      "chest": {"rot": (4, 0, -55)}, "head": {"rot": (-6, 0, 60)},
                      "upper_arm.R": {"rot": (-70, 70, 0)}, "forearm.R": {"rot": (-25, 0, 0)}, "hand.R": {"rot": (40, 0, 0)}})
tw_hit = merge(TWO, lunge_legs, {"hips": {"loc": (0, -0.05, -0.1), "rot": (0, 0, 15)}, "spine": {"rot": (6, 0, 22)},
                                 "chest": {"rot": (6, 0, 55)}, "head": {"rot": (-6, 0, -55)},
                                 "upper_arm.R": {"rot": (-80, 25, 0)}, "forearm.R": {"rot": (-5, 0, 0)}, "hand.R": {"rot": (55, 0, 0)}})
strike("TwoH_Sweep", TWO, 8, tw_wind, 12, tw_hit, 26)

# two-handed overhead smash (windup f16 = charge hold, live to f21, ends f40)
th_up = merge(TWO, {"hips": {"loc": (0, 0.03, 0)}, "spine": {"rot": (-10, 0, -6)}, "chest": {"rot": (-22, 0, -8)},
                    "head": {"rot": (-10, 0, 10)},
                    "upper_arm.R": {"rot": (-170, 10, 0)}, "forearm.R": {"rot": (-20, 0, 0)}, "hand.R": {"rot": (45, 0, 0)}})
th_dn = merge(TWO, {"hips": {"loc": (0, -0.08, -0.28)}, "spine": {"rot": (22, 0, 2)}, "chest": {"rot": (40, 0, 4)},
                    "head": {"rot": (-42, 0, -2)},
                    "thigh.L": {"rot": (-58, -4, 0)}, "shin.L": {"rot": (72, 0, 0)}, "foot.L": {"rot": (-14, 0, 0)},
                    "thigh.R": {"rot": (30, 4, 0)}, "shin.R": {"rot": (22, 0, 0)}, "foot.R": {"rot": (-52, 0, 0)},
                    "upper_arm.R": {"rot": (-108, 5, 0)}, "forearm.R": {"rot": (-5, 0, 0)}, "hand.R": {"rot": (70, 0, 0)}})
th_dip = merge(TWO, {"hips": {"loc": (0, 0.02, -0.09)}, "spine": {"rot": (10, 0, -10)}, "chest": {"rot": (8, 0, -12)}})
strike("TwoH_Heavy", TWO, 16, th_up, 21, th_dn, 40, follow=0.12, extra=[(6, th_dip), (30, th_dn)])

# full spin with the weapon held out (windup f6, live f8-f20, ends f30)
spin_arms = {"spine": {"rot": (6, 0, 0)}, "chest": {"rot": (6, 0, -20)}, "head": {"rot": (-6, 0, 20)},
             "upper_arm.R": {"rot": (-80, 65, 0)}, "forearm.R": {"rot": (-10, 0, 0)}, "hand.R": {"rot": (55, 0, 0)}}
def spin_at(angle, drop=0.12):
    return merge(TWO, spin_arms, {"hips": {"loc": (0, 0, -drop), "rot": (0, 0, angle)}})
make_action("Spin", [(0, TWO), (6, spin_at(-35)), (9, spin_at(55)), (12, spin_at(145)), (15, spin_at(235)),
                     (18, spin_at(325)), (21, spin_at(395)), (30, merge(TWO, {"hips": {"loc": (0, 0, -0.03), "rot": (0, 0, 360)}}))])

# whip lash: a wide, high one-handed arc (windup f7, live to f13, ends f26)
la_wind = merge(BASE, {"hips": {"rot": (0, 0, -12)}, "spine": {"rot": (2, 0, -15)}, "chest": {"rot": (-6, 0, -45)},
                       "head": {"rot": (-6, 0, 45)},
                       "upper_arm.R": {"rot": (-110, 75, 0)}, "forearm.R": {"rot": (-30, 0, 0)}, "hand.R": {"rot": (40, 0, 0)},
                       "upper_arm.L": {"rot": (-30, -30, 0)}, "forearm.L": {"rot": (-40, 0, 0)}})
la_hit = merge(BASE, lunge_legs, {"hips": {"loc": (0, -0.05, -0.1), "rot": (0, 0, 12)}, "spine": {"rot": (6, 0, 15)},
                                  "chest": {"rot": (8, 0, 50)}, "head": {"rot": (-6, 0, -45)},
                                  "upper_arm.R": {"rot": (-95, 20, 0)}, "forearm.R": {"rot": (-5, 0, 0)}, "hand.R": {"rot": (60, 0, 0)},
                                  "upper_arm.L": {"rot": (10, -40, 0)}, "forearm.L": {"rot": (-30, 0, 0)}})
strike("Lash", BASE, 7, la_wind, 13, la_hit, 26, follow=0.25)

# one-handed thrust (windup f7, live to f11, ends f22)
strike("Thrust", BASE, 7, cr_draw, 11, cr_stab, 22, follow=0.12)

# ================================================================ combo finishers, heavy follow-ups and
# the attacks out of a roll, a backstep or a sprint (see WeaponData: light chains end on a finisher,
# a second heavy press follows up, and dodges and sprints have their own attacks)
crouch_legs = {"hips": {"loc": (0, 0, -0.2)},
               "thigh.L": {"rot": (-50, -3, 0)}, "shin.L": {"rot": (70, 0, 0)}, "foot.L": {"rot": (-18, 0, 0)},
               "thigh.R": {"rot": (-10, 3, 0)}, "shin.R": {"rot": (60, 0, 0)}, "foot.R": {"rot": (-40, 0, 0)}}
air_legs = {"hips": {"loc": (0, 0.0, 0.28)},
            "thigh.L": {"rot": (-70, -4, 0)}, "shin.L": {"rot": (95, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)},
            "thigh.R": {"rot": (-25, 4, 0)}, "shin.R": {"rot": (80, 0, 0)}, "foot.R": {"rot": (-20, 0, 0)}}
slam_legs = {"hips": {"loc": (0, -0.1, -0.3)},
             "thigh.L": {"rot": (-62, -4, 0)}, "shin.L": {"rot": (78, 0, 0)}, "foot.L": {"rot": (-14, 0, 0)},
             "thigh.R": {"rot": (32, 4, 0)}, "shin.R": {"rot": (26, 0, 0)}, "foot.R": {"rot": (-55, 0, 0)}}

# light 3, one-handed: an overhead chop that ends the chain (windup f8, live to f12, ends f28)
l3_up = merge(BASE, {"hips": {"loc": (0, 0.03, 0.0)}, "spine": {"rot": (-8, 0, -4)}, "chest": {"rot": (-16, 0, -8)},
                     "head": {"rot": (-8, 0, 6)},
                     "upper_arm.R": {"rot": (-168, 6, 0)}, "forearm.R": {"rot": (-25, 0, 0)}, "hand.R": {"rot": (30, 0, 0)},
                     "upper_arm.L": {"rot": (-30, -22, 0)}, "forearm.L": {"rot": (-55, 0, 0)}})
l3_dn = merge(BASE, lunge_legs, {"hips": {"loc": (0, -0.07, -0.18)}, "spine": {"rot": (14, 0, 3)}, "chest": {"rot": (26, 0, 6)},
                                 "head": {"rot": (-28, 0, -4)},
                                 "upper_arm.R": {"rot": (-84, 5, 0)}, "forearm.R": {"rot": (-8, 0, 0)}, "hand.R": {"rot": (45, 0, 0)},
                                 "upper_arm.L": {"rot": (5, -28, 0)}, "forearm.L": {"rot": (-35, 0, 0)}})
l3_dip = merge(BASE, {"hips": {"loc": (0, 0.02, -0.06)}, "chest": {"rot": (8, 0, 4)},
                      "upper_arm.R": {"rot": (-60, 8, 0)}, "forearm.R": {"rot": (-85, 0, 0)}})
strike("Light3", BASE, 8, l3_up, 12, l3_dn, 28, follow=0.15, extra=[(3, l3_dip)])

# heavy 2, one-handed: a wide backhand sweep, left to right (windup f12 = charge hold, live to f16, ends f34)
h2_wind = merge(BASE, {"hips": {"loc": (0, 0.0, -0.06), "rot": (0, 0, 14)}, "spine": {"rot": (4, 0, 18)},
                       "chest": {"rot": (2, 0, 50)}, "head": {"rot": (-6, 0, -45)},
                       "upper_arm.R": {"rot": (-75, -40, 0)}, "forearm.R": {"rot": (-70, 0, 0)}, "hand.R": {"rot": (20, 0, 0)},
                       "upper_arm.L": {"rot": (-20, -30, 0)}, "forearm.L": {"rot": (-60, 0, 0)}})
h2_hit = merge(BASE, lunge_legs, {"hips": {"loc": (0, -0.06, -0.14), "rot": (0, 0, -14)}, "spine": {"rot": (8, 0, -18)},
                                  "chest": {"rot": (8, 0, -50)}, "head": {"rot": (-8, 0, 45)},
                                  "upper_arm.R": {"rot": (-85, 72, 0)}, "forearm.R": {"rot": (-8, 0, 0)}, "hand.R": {"rot": (20, 0, 0)},
                                  "upper_arm.L": {"rot": (-30, -15, 0)}, "forearm.L": {"rot": (-50, 0, 0)}})
h2_dip = merge(BASE, {"hips": {"loc": (0, 0.02, -0.08), "rot": (0, 0, 6)}, "chest": {"rot": (6, 0, 20)},
                      "upper_arm.R": {"rot": (-45, -15, 0)}, "forearm.R": {"rot": (-85, 0, 0)}})
strike("Heavy2", BASE, 12, h2_wind, 16, h2_hit, 34, follow=0.15, extra=[(4, h2_dip)])

# out of a roll, one-handed: a rising diagonal slash from a crouch (windup f5, live to f9, ends f24)
rs_low = merge(BASE, crouch_legs, {"spine": {"rot": (14, 0, -10)}, "chest": {"rot": (20, 0, -30)}, "head": {"rot": (-20, 0, 25)},
                                   "upper_arm.R": {"rot": (15, 35, 0)}, "forearm.R": {"rot": (-35, 0, 0)}, "hand.R": {"rot": (-30, 0, 0)},
                                   "upper_arm.L": {"rot": (-35, -20, 0)}, "forearm.L": {"rot": (-45, 0, 0)}})
rs_high = merge(BASE, lunge_legs, {"spine": {"rot": (-4, 0, 10)}, "chest": {"rot": (-12, 0, 30)}, "head": {"rot": (-2, 0, -20)},
                                   "upper_arm.R": {"rot": (-140, 10, 0)}, "forearm.R": {"rot": (-20, 0, 0)}, "hand.R": {"rot": (35, 0, 0)},
                                   "upper_arm.L": {"rot": (10, -30, 0)}, "forearm.L": {"rot": (-30, 0, 0)}})
strike("RollSlash", BASE, 5, rs_low, 9, rs_high, 24, follow=0.12)

# out of a sprint, one-handed: a leap into an overhead slam (windup f10 in the air, live to f14, ends f32)
lp_air = merge(BASE, air_legs, {"spine": {"rot": (-10, 0, -4)}, "chest": {"rot": (-20, 0, -8)}, "head": {"rot": (-6, 0, 6)},
                                "upper_arm.R": {"rot": (-172, 5, 0)}, "forearm.R": {"rot": (-15, 0, 0)}, "hand.R": {"rot": (50, 0, 0)},
                                "upper_arm.L": {"rot": (-50, -40, 0)}, "forearm.L": {"rot": (-40, 0, 0)}})
lp_slam = merge(BASE, slam_legs, {"spine": {"rot": (20, 0, 4)}, "chest": {"rot": (36, 0, 8)}, "head": {"rot": (-38, 0, -4)},
                                  "upper_arm.R": {"rot": (-100, 5, 0)}, "forearm.R": {"rot": (-5, 0, 0)}, "hand.R": {"rot": (70, 0, 0)},
                                  "upper_arm.L": {"rot": (-20, -35, 0)}, "forearm.L": {"rot": (-30, 0, 0)}})
lp_crouch = merge(BASE, crouch_legs, {"chest": {"rot": (12, 0, -4)},
                                      "upper_arm.R": {"rot": (-70, 8, 0)}, "forearm.R": {"rot": (-80, 0, 0)}})
strike("Leap", BASE, 10, lp_air, 14, lp_slam, 32, follow=0.1, extra=[(3, lp_crouch), (22, lp_slam)])

# two-handed overhead that ends the chain (windup f9, live to f13, ends f30)
to_up = merge(TWO, {"hips": {"loc": (0, 0.03, 0)}, "spine": {"rot": (-8, 0, -6)}, "chest": {"rot": (-18, 0, -8)},
                    "head": {"rot": (-8, 0, 10)},
                    "upper_arm.R": {"rot": (-165, 10, 0)}, "forearm.R": {"rot": (-25, 0, 0)}, "hand.R": {"rot": (40, 0, 0)}})
to_dn = merge(TWO, lunge_legs, {"hips": {"loc": (0, -0.07, -0.2)}, "spine": {"rot": (16, 0, 2)}, "chest": {"rot": (30, 0, 4)},
                                "head": {"rot": (-32, 0, -2)},
                                "upper_arm.R": {"rot": (-92, 5, 0)}, "forearm.R": {"rot": (-6, 0, 0)}, "hand.R": {"rot": (60, 0, 0)}})
to_dip = merge(TWO, {"hips": {"loc": (0, 0.02, -0.07)}, "spine": {"rot": (8, 0, -10)}, "chest": {"rot": (6, 0, -12)}})
strike("TwoH_Overhead", TWO, 9, to_up, 13, to_dn, 30, follow=0.12, extra=[(3, to_dip)])

# two-handed heavy follow-up: a wheeling backhand sweep, left to right (windup f14 = charge, live to f19, ends f38)
t2_wind = merge(TWO, {"hips": {"loc": (0, 0, -0.06), "rot": (0, 0, 18)}, "spine": {"rot": (4, 0, 20)},
                      "chest": {"rot": (4, 0, 60)}, "head": {"rot": (-6, 0, -55)},
                      "upper_arm.R": {"rot": (-75, 0, 0)}, "forearm.R": {"rot": (-40, 0, 0)}, "hand.R": {"rot": (45, 0, 0)}})
t2_hit = merge(TWO, lunge_legs, {"hips": {"loc": (0, -0.06, -0.14), "rot": (0, 0, -18)}, "spine": {"rot": (8, 0, -24)},
                                 "chest": {"rot": (8, 0, -58)}, "head": {"rot": (-8, 0, 60)},
                                 "upper_arm.R": {"rot": (-75, 72, 0)}, "forearm.R": {"rot": (-15, 0, 0)}, "hand.R": {"rot": (45, 0, 0)}})
t2_dip = merge(TWO, {"hips": {"loc": (0, 0.02, -0.09), "rot": (0, 0, 8)}, "spine": {"rot": (8, 0, 6)}, "chest": {"rot": (8, 0, 25)}})
strike("TwoH_Heavy2", TWO, 14, t2_wind, 19, t2_hit, 38, follow=0.15, extra=[(5, t2_dip)])

# out of a roll, two-handed: an upswing from a crouch (windup f6, live to f10, ends f27)
tr_low = merge(TWO, crouch_legs, {"spine": {"rot": (16, 0, -14)}, "chest": {"rot": (22, 0, -32)}, "head": {"rot": (-22, 0, 30)},
                                  "upper_arm.R": {"rot": (10, 30, 0)}, "forearm.R": {"rot": (-30, 0, 0)}, "hand.R": {"rot": (-20, 0, 0)}})
tr_high = merge(TWO, lunge_legs, {"spine": {"rot": (-4, 0, 12)}, "chest": {"rot": (-14, 0, 30)}, "head": {"rot": (-2, 0, -18)},
                                  "upper_arm.R": {"rot": (-140, 20, 0)}, "forearm.R": {"rot": (-25, 0, 0)}, "hand.R": {"rot": (35, 0, 0)}})
strike("TwoH_Rising", TWO, 6, tr_low, 10, tr_high, 27, follow=0.12)

# out of a sprint, two-handed: a leap into an overhead slam (windup f11 in the air, live to f15, ends f36)
tl_air = merge(TWO, air_legs, {"spine": {"rot": (-10, 0, -6)}, "chest": {"rot": (-22, 0, -8)}, "head": {"rot": (-8, 0, 10)},
                               "upper_arm.R": {"rot": (-170, 10, 0)}, "forearm.R": {"rot": (-20, 0, 0)}, "hand.R": {"rot": (45, 0, 0)}})
tl_slam = merge(TWO, slam_legs, {"spine": {"rot": (22, 0, 2)}, "chest": {"rot": (40, 0, 4)}, "head": {"rot": (-42, 0, -2)},
                                 "upper_arm.R": {"rot": (-105, 5, 0)}, "forearm.R": {"rot": (-5, 0, 0)}, "hand.R": {"rot": (68, 0, 0)}})
tl_crouch = merge(TWO, crouch_legs, {"chest": {"rot": (12, 0, -14)}})
strike("TwoH_Leap", TWO, 11, tl_air, 15, tl_slam, 36, follow=0.1, extra=[(3, tl_crouch), (25, tl_slam)])

# out of a backstep, two-handed: a lunging thrust (windup f7, live to f11, ends f25)
tt_draw = merge(TWO, {"spine": {"rot": (0, 0, -16)}, "chest": {"rot": (-4, 0, -30)}, "head": {"rot": (-8, 0, 30)},
                      "upper_arm.R": {"rot": (35, 12, 0)}, "forearm.R": {"rot": (-100, 0, 0)}, "hand.R": {"rot": (70, 0, 0)}})
tt_stab = merge(TWO, lunge_legs, {"spine": {"rot": (8, 0, 4)}, "chest": {"rot": (12, 0, 10)}, "head": {"rot": (-15, 0, -6)},
                                  "upper_arm.R": {"rot": (-85, 8, 0)}, "forearm.R": {"rot": (-5, 0, 0)}, "hand.R": {"rot": (40, 0, 0)}})
strike("TwoH_Thrust", TWO, 7, tt_draw, 11, tt_stab, 25, follow=0.12)

# ================================================================ dual blades (the Twin Fangs split)
# both arms cut: an inward X-slash from arms spread wide (windup f6, live to f10, ends f24)
tc_wide = merge(BASE, {"spine": {"rot": (-2, 0, 0)}, "chest": {"rot": (-8, 0, 0)}, "head": {"rot": (-4, 0, 0)},
                       "upper_arm.R": {"rot": (-60, 70, 0)}, "forearm.R": {"rot": (-30, 0, 0)}, "hand.R": {"rot": (20, 0, 0)},
                       "upper_arm.L": {"rot": (-60, -70, 0)}, "forearm.L": {"rot": (-30, 0, 0)}, "hand.L": {"rot": (20, 0, 0)}})
tc_cross = merge(BASE, lunge_legs, {"spine": {"rot": (8, 0, 0)}, "chest": {"rot": (14, 0, 0)}, "head": {"rot": (-16, 0, 0)},
                                    "upper_arm.R": {"rot": (-85, -15, 0)}, "forearm.R": {"rot": (-10, 0, 0)}, "hand.R": {"rot": (25, 0, 0)},
                                    "upper_arm.L": {"rot": (-85, 15, 0)}, "forearm.L": {"rot": (-10, 0, 0)}, "hand.L": {"rot": (25, 0, 0)}})
strike("Twin_Cross", BASE, 6, tc_wide, 10, tc_cross, 24, follow=0.15)

# both blades from crossed overhead, rent down and outward: the finisher (windup f9, live to f13, ends f30)
tr_cross = merge(BASE, {"hips": {"loc": (0, 0.03, 0.0)}, "spine": {"rot": (-8, 0, 0)}, "chest": {"rot": (-14, 0, 0)},
                        "head": {"rot": (-6, 0, 0)},
                        "upper_arm.R": {"rot": (-165, -12, 0)}, "forearm.R": {"rot": (-30, 0, 0)}, "hand.R": {"rot": (30, 0, 0)},
                        "upper_arm.L": {"rot": (-165, 12, 0)}, "forearm.L": {"rot": (-30, 0, 0)}, "hand.L": {"rot": (30, 0, 0)}})
tr_rend = merge(BASE, lunge_legs, {"hips": {"loc": (0, -0.07, -0.18)}, "spine": {"rot": (14, 0, 0)}, "chest": {"rot": (24, 0, 0)},
                                   "head": {"rot": (-26, 0, 0)},
                                   "upper_arm.R": {"rot": (-62, 40, 0)}, "forearm.R": {"rot": (-8, 0, 0)}, "hand.R": {"rot": (45, 0, 0)},
                                   "upper_arm.L": {"rot": (-62, -40, 0)}, "forearm.L": {"rot": (-8, 0, 0)}, "hand.L": {"rot": (45, 0, 0)}})
tr_dip = merge(BASE, {"hips": {"loc": (0, 0.02, -0.06)}, "chest": {"rot": (8, 0, 0)},
                      "upper_arm.R": {"rot": (-50, 10, 0)}, "forearm.R": {"rot": (-90, 0, 0)},
                      "upper_arm.L": {"rot": (-50, -10, 0)}, "forearm.L": {"rot": (-90, 0, 0)}})
strike("Twin_Rend", BASE, 9, tr_cross, 13, tr_rend, 30, follow=0.12, extra=[(3, tr_dip)])

# transform flourish (15 frames; the weapon changes at f8)
tf1 = merge(BASE, {"chest": {"rot": (0, 0, -15)}, "head": {"rot": (-10, 0, 15)},
                   "upper_arm.R": {"rot": (-55, 25, 0)}, "forearm.R": {"rot": (-95, 0, 0)}, "hand.R": {"rot": (-55, 0, 0)}})
tf2 = merge(BASE, {"chest": {"rot": (4, 0, -5)},
                   "upper_arm.R": {"rot": (-40, 15, 0)}, "forearm.R": {"rot": (-70, 0, 0)}, "hand.R": {"rot": (50, 0, 0)}})
make_action("Transform", [(0, BASE), (6, tf1), (9, tf2, "BACK", "EASE_OUT"), (15, BASE)])

# ================================================================ strafing (lock-on)
# Sidestep cycle to the left (20 frames): left foot steps out, the right foot follows.
# Walking backwards is the run cycle played in reverse, so it needs no animation.
STRAFE_LEGS = [
    {"hips": {"loc": (0, 0, -0.07)},
     "thigh.L": {"rot": (-6, -18, 0)}, "shin.L": {"rot": (10, 0, 0)}, "foot.L": {"rot": (-4, 18, 0)},
     "thigh.R": {"rot": (4, 10, 0)}, "shin.R": {"rot": (8, 0, 0)}, "foot.R": {"rot": (-12, -10, 0)}},
    {"hips": {"loc": (0, 0, -0.03)},
     "thigh.L": {"rot": (-6, -10, 0)}, "shin.L": {"rot": (12, 0, 0)}, "foot.L": {"rot": (-6, 10, 0)},
     "thigh.R": {"rot": (-22, -4, 0)}, "shin.R": {"rot": (45, 0, 0)}, "foot.R": {"rot": (-23, 4, 0)}},
    {"hips": {"loc": (0, 0, -0.03)},
     "thigh.L": {"rot": (-6, -4, 0)}, "shin.L": {"rot": (10, 0, 0)}, "foot.L": {"rot": (-4, 4, 0)},
     "thigh.R": {"rot": (4, -4, 0)}, "shin.R": {"rot": (8, 0, 0)}, "foot.R": {"rot": (-12, 4, 0)}},
    {"hips": {"loc": (0, 0, -0.01)},
     "thigh.L": {"rot": (-20, -22, 0)}, "shin.L": {"rot": (40, 0, 0)}, "foot.L": {"rot": (-20, 22, 0)},
     "thigh.R": {"rot": (4, 2, 0)}, "shin.R": {"rot": (8, 0, 0)}, "foot.R": {"rot": (-12, -2, 0)}},
]

def upper_body(stance):
    return {k: v for k, v in stance.items() if not k.startswith(("hips", "thigh", "shin", "foot"))}

def strafe(name, stance, right):
    legs = [flip(l) if right else l for l in STRAFE_LEGS]
    frames = [0, 5, 10, 15, 20]
    poses = [merge(upper_body(stance), l) for l in legs + [legs[0]]]
    make_action(name, list(zip(frames, poses)))

strafe("StrafeL", BASE, False)
strafe("StrafeR", BASE, True)
strafe("TwoH_StrafeL", TWO, False)
strafe("TwoH_StrafeR", TWO, True)

# diagonals (locked on, moving at 45 degrees): each key is the run's legs blended half and half with
# the strafe's, so the game can pick from eight directions instead of four
def legs_of(p):
    return {k: v for k, v in p.items() if k.startswith(("hips", "thigh", "shin", "foot"))}

def blend(a, b, t=0.5):
    out = {}
    for k in set(a) | set(b):
        sa, sb = a.get(k, {}), b.get(k, {})
        out[k] = {key: tuple(x * (1 - t) + y * t for x, y in zip(sa.get(key, (0, 0, 0)), sb.get(key, (0, 0, 0))))
                  for key in ("rot", "loc")}
    return out

RUN_KEYS = [rc, rp, flip_legs(rc), flip_legs(rp)]
RUN_BACK = [rc, flip_legs(rp), flip_legs(rc), rp]  # the run cycle played backwards

def diagonal(name, stance, right, back):
    side = [flip(l) if right else l for l in STRAFE_LEGS]
    legs = [blend(legs_of(r), l) for r, l in zip(RUN_BACK if back else RUN_KEYS, side)]
    poses = [merge(upper_body(stance), l) for l in legs + [legs[0]]]
    make_action(name, list(zip([0, 5, 10, 15, 20], poses)))

for prefix, stance in (("", BASE), ("TwoH_", TWO)):
    diagonal(prefix + "StrafeFL", stance, False, False)
    diagonal(prefix + "StrafeFR", stance, True, False)
    diagonal(prefix + "StrafeBL", stance, False, True)
    diagonal(prefix + "StrafeBR", stance, True, True)

# ================================================================ quickstep (Bloodborne's locked-on dodge)
# A low, fast dash: push off, glide with the feet tucked, land wide, recover. 14 frames
# (the game plays it in 0.36 s). Left, right (mirrored) and back; forward is still a roll.
QS_LEFT = [  # frames 2, 6, 10: dashing to its left (+X)
    ({"hips": {"loc": (0, 0, -0.16)},
      "thigh.L": {"rot": (-6, -24, 0)}, "shin.L": {"rot": (20, 0, 0)}, "foot.L": {"rot": (-6, 24, 0)},
      "thigh.R": {"rot": (-10, -8, 0)}, "shin.R": {"rot": (38, 0, 0)}, "foot.R": {"rot": (-28, 8, 0)}}, 10),
    ({"hips": {"loc": (0, 0, -0.21)},
      "thigh.L": {"rot": (-22, -12, 0)}, "shin.L": {"rot": (44, 0, 0)}, "foot.L": {"rot": (-22, 12, 0)},
      "thigh.R": {"rot": (-16, -12, 0)}, "shin.R": {"rot": (44, 0, 0)}, "foot.R": {"rot": (-28, 12, 0)}}, 15),
    ({"hips": {"loc": (0, 0, -0.18)},
      "thigh.L": {"rot": (-8, -26, 0)}, "shin.L": {"rot": (26, 0, 0)}, "foot.L": {"rot": (-18, 26, 0)},
      "thigh.R": {"rot": (-4, 6, 0)}, "shin.R": {"rot": (22, 0, 0)}, "foot.R": {"rot": (-18, -6, 0)}}, 6),
]
QS_BACK = [
    ({"hips": {"loc": (0, 0, -0.15)},
      "thigh.L": {"rot": (-26, -3, 0)}, "shin.L": {"rot": (46, 0, 0)}, "foot.L": {"rot": (-20, 0, 0)},
      "thigh.R": {"rot": (20, 3, 0)}, "shin.R": {"rot": (16, 0, 0)}, "foot.R": {"rot": (-36, 0, 0)}}, 14),
    ({"hips": {"loc": (0, 0, -0.21)},
      "thigh.L": {"rot": (-32, -3, 0)}, "shin.L": {"rot": (52, 0, 0)}, "foot.L": {"rot": (-20, 0, 0)},
      "thigh.R": {"rot": (-4, 3, 0)}, "shin.R": {"rot": (52, 0, 0)}, "foot.R": {"rot": (-48, 0, 0)}}, 18),
    ({"hips": {"loc": (0, 0, -0.17)},
      "thigh.L": {"rot": (-30, -3, 0)}, "shin.L": {"rot": (44, 0, 0)}, "foot.L": {"rot": (-14, 0, 0)},
      "thigh.R": {"rot": (26, 3, 0)}, "shin.R": {"rot": (20, 0, 0)}, "foot.R": {"rot": (-46, 0, 0)}}, 8),
]

def quickstep(name, stance, keys, axis, sign):
    """keys: (legs, lean) for frames 2, 6, 10. axis 1 leans sideways (Y), 0 forward (X)."""
    poses = [(0, stance)]
    for frame, (legs, lean) in zip((2, 6, 10), keys):
        p = merge(upper_body(stance), legs)
        for bone, k in (("spine", 1.0), ("chest", 0.7)):
            r = list(stance.get(bone, {}).get("rot", (0, 0, 0)))
            r[axis] += lean * k * sign
            p[bone] = {"rot": tuple(r)}
        poses.append((frame, p))
    poses.append((14, stance))
    make_action(name, poses)

QS_RIGHT = [(flip(legs), lean) for legs, lean in QS_LEFT]
for prefix, stance in (("", BASE), ("TwoH_", TWO)):
    quickstep(prefix + "QuickstepL", stance, QS_LEFT, 1, 1.0)
    quickstep(prefix + "QuickstepR", stance, QS_RIGHT, 1, -1.0)
    quickstep(prefix + "QuickstepB", stance, QS_BACK, 0, 1.0)

# ================================================================ the left-hand pistol
# raise and fire (shot at f5), recoil, lower. 18 frames.
aim = merge(BASE, {"spine": {"rot": (4, 0, -6)}, "chest": {"rot": (2, 0, -14)}, "head": {"rot": (-6, 0, 12)},
                   "upper_arm.L": {"rot": (-86, -4, 0)}, "forearm.L": {"rot": (-2, 0, 0)}, "hand.L": {"rot": (0, 0, 0)}})
recoil = merge(aim, {"upper_arm.L": {"rot": (-100, -4, 0)}, "forearm.L": {"rot": (-22, 0, 0)}, "chest": {"rot": (-2, 0, -12)}})
make_action("Shoot", [(0, BASE), (4, aim), (5, aim), (7, recoil, "BACK", "EASE_OUT"), (11, aim), (18, BASE)])

# ================================================================ the Fallen Hunter (the knight as a boss)
# poise broken: reels, drops to one knee, holds (the critical-hit window), rises. 76 frames;
# the game holds frames 9-60 while a critical hit can land (hunter.gd).
kn_reel = merge(BASE, {"hips": {"loc": (0, 0.06, -0.06)}, "spine": {"rot": (-10, 0, 0)}, "chest": {"rot": (-18, 0, 0)},
                       "head": {"rot": (-14, 0, 0)}, "upper_arm.L": {"rot": (-30, -35, 0)}, "upper_arm.R": {"rot": (-25, 35, 0)}})
kneel = merge(BASE, {"hips": {"loc": (0, 0.04, -0.4)}, "spine": {"rot": (22, 0, 0)}, "chest": {"rot": (18, 0, 0)},
                     "head": {"rot": (14, 0, 0)},
                     "thigh.L": {"rot": (-85, -4, 0)}, "shin.L": {"rot": (88, 0, 0)}, "foot.L": {"rot": (-2, 0, 0)},
                     "thigh.R": {"rot": (8, 4, 0)}, "shin.R": {"rot": (95, 0, 0)}, "foot.R": {"rot": (-50, 0, 0)},
                     "upper_arm.R": {"rot": (-20, 12, 0)}, "forearm.R": {"rot": (-30, 0, 0)}, "hand.R": {"rot": (20, 0, 0)},
                     "upper_arm.L": {"rot": (-35, -8, 0)}, "forearm.L": {"rot": (-40, 0, 0)}})
kneel_b = merge(kneel, {"hips": {"loc": (0, 0.04, -0.38)}, "chest": {"rot": (14, 0, 0)}, "head": {"rot": (8, 0, 0)}})
kn_rise = merge(BASE, {"hips": {"loc": (0, 0.02, -0.2)}, "spine": {"rot": (14, 0, 0)}, "chest": {"rot": (8, 0, 0)},
                       "thigh.L": {"rot": (-50, -4, 0)}, "shin.L": {"rot": (60, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)},
                       "thigh.R": {"rot": (-10, 4, 0)}, "shin.R": {"rot": (50, 0, 0)}, "foot.R": {"rot": (-30, 0, 0)}})
make_action("Kneel", [(0, BASE), (4, kn_reel), (9, kneel, "BOUNCE", "EASE_OUT"), (30, kneel_b), (52, kneel), (60, kneel),
                      (68, kn_rise), (76, BASE)])

# frenzy (phase two): crouches, then throws its arms wide and head back. 36 frames, the
# roar lands at f12 (WeaponData.ANIM_MARKS["Frenzy"]).
fz_crouch = merge(BASE, {"hips": {"loc": (0, 0, -0.16)}, "spine": {"rot": (24, 0, 0)}, "chest": {"rot": (20, 0, 0)},
                         "head": {"rot": (10, 0, 0)},
                         "thigh.L": {"rot": (-40, -4, 0)}, "shin.L": {"rot": (55, 0, 0)}, "foot.L": {"rot": (-15, 0, 0)},
                         "thigh.R": {"rot": (-10, 4, 0)}, "shin.R": {"rot": (45, 0, 0)}, "foot.R": {"rot": (-35, 0, 0)},
                         "upper_arm.L": {"rot": (-30, -10, 30)}, "forearm.L": {"rot": (-90, 0, 0)},
                         "upper_arm.R": {"rot": (-30, 10, -30)}, "forearm.R": {"rot": (-90, 0, 0)}})
fz_roar = merge(BASE, {"hips": {"loc": (0, 0, 0.02)}, "spine": {"rot": (-10, 0, 0)}, "chest": {"rot": (-18, 0, 0)},
                       "head": {"rot": (-30, 0, 0)},
                       "upper_arm.L": {"rot": (-40, -80, 0)}, "forearm.L": {"rot": (-20, 0, 0)},
                       "upper_arm.R": {"rot": (-40, 80, 0)}, "forearm.R": {"rot": (-20, 0, 0)}})
fz_shake = merge(fz_roar, {"chest": {"rot": (-15, 2, 0)}, "head": {"rot": (-27, 0, 4)}})
make_action("Frenzy", [(0, BASE), (9, fz_crouch), (12, fz_roar, "BACK", "EASE_OUT"), (18, fz_shake), (24, fz_roar),
                       (36, BASE)])

arm.animation_data.action = bpy.data.actions["Idle"]

# ---------------------------------------------------------------- export
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
knight.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=os.path.join(OUT, "knight.glb"), export_format="GLB",
    use_selection=True, export_animation_mode="ACTIONS", export_apply=False, export_yup=True)
# a weapon in the hand of the saved .blend, for previews (not exported)
if os.environ.get("PREVIEW_WEAPON"):
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "weapons", "source"))
    import build_weapons
    wob = build_weapons.build(os.environ["PREVIEW_WEAPON"], scene.collection)
    wob.parent = arm
    wob.parent_type = "BONE"
    wob.parent_bone = "sword"
    grip = arm_data.bones["sword"]
    wob.location = (0, -(grip.tail_local - grip.head_local).length, 0)  # bone parenting starts at the tail
    wob.rotation_euler = (math.radians(-90), 0, 0)  # weapon +Z runs along the bone
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "knight.blend"))
print("BONES", len(arm_data.bones), "VERTS", len(knight.data.vertices),
      "TRIS", sum(len(p.vertices) - 2 for p in knight.data.polygons))
print("ACTIONS", [(a.name, tuple(a.frame_range)) for a in bpy.data.actions])
