"""Build a rigged, animated stone golem in Blender (run headless).

blender -b -P build_golem.py -- OUT_DIR

Character faces -Y (Blender front), Z up. Left side = +X.
Body is made of rocks, each rigidly bound (weight 1.0) to one bone, so the
mesh never smears; glowing orbs sit in the joints to hide the gaps.
"""
import bpy, bmesh, math, random, sys, os
from mathutils import Vector, Euler, Quaternion, noise

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp/golem"
os.makedirs(OUT, exist_ok=True)

# ---------------------------------------------------------------- reset
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30

# ---------------------------------------------------------------- skeleton
# name: (head, tail, parent)
BONES = {
    "root":  ((0, 0, 0),        (0, 0, 0.4),       None),
    "hips":  ((0, 0, 1.35),     (0, 0, 1.7),       "root"),
    "spine": ((0, 0, 1.7),      (0, 0, 2.2),       "hips"),
    "chest": ((0, 0, 2.2),      (0, 0, 3.0),       "spine"),
    "head":  ((0, -0.2, 3.0),   (0, -0.2, 3.5),    "chest"),
}
SIDE = {
    "shoulder":  ((0.3, 0, 2.8),     (0.95, 0, 2.85),    "chest"),
    "upper_arm": ((0.95, 0, 2.85),   (1.12, 0, 1.95),    "shoulder"),
    "forearm":   ((1.12, 0, 1.95),   (1.2, -0.08, 1.05), "upper_arm"),
    "hand":      ((1.2, -0.08, 1.05), (1.2, -0.12, 0.55), "forearm"),
    "thigh":     ((0.45, 0, 1.35),   (0.5, 0, 0.78),     "hips"),
    "shin":      ((0.5, 0, 0.78),    (0.5, 0, 0.22),     "thigh"),
    "foot":      ((0.5, 0, 0.22),    (0.5, -0.5, 0.08),  "shin"),
}
for n, (h, t, p) in SIDE.items():
    for s, sx in (("L", 1), ("R", -1)):
        par = p if p in BONES else f"{p}.{s}"
        BONES[f"{n}.{s}"] = ((h[0] * sx, h[1], h[2]), (t[0] * sx, t[1], t[2]), par)

arm_data = bpy.data.armatures.new("GolemRig")
arm = bpy.data.objects.new("GolemRig", arm_data)
scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
for name, (h, t, p) in BONES.items():
    eb = arm_data.edit_bones.new(name)
    eb.head, eb.tail = Vector(h), Vector(t)
    eb.roll = 0
for name, (h, t, p) in BONES.items():
    if p:
        eb = arm_data.edit_bones[name]
        eb.parent = arm_data.edit_bones[p]
        eb.use_connect = False
bpy.ops.object.mode_set(mode="OBJECT")

# ---------------------------------------------------------------- materials
def mat_stone():
    m = bpy.data.materials.new("Stone")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    ca = nt.nodes.new("ShaderNodeVertexColor")
    ca.layer_name = "Col"
    nt.links.new(ca.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.92
    return m

def mat_glow():
    m = bpy.data.materials.new("Glow")
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (1.0, 0.45, 0.08, 1)
    bsdf.inputs["Emission Color"].default_value = (1.0, 0.42, 0.06, 1)
    bsdf.inputs["Emission Strength"].default_value = 6.0
    return m

STONE, GLOW = mat_stone(), mat_glow()

# ---------------------------------------------------------------- rocks
parts = []

def rock(bone, center, size, seed, rot=(0, 0, 0), tint=1.0, mossy=True):
    rng = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=2, use_grid_fill=True)
    off = Vector((rng.uniform(0, 100), rng.uniform(0, 100), rng.uniform(0, 100)))
    for v in bm.verts:
        p = v.co.copy()
        sph = p.normalized() * 0.62
        p = p.lerp(sph, 0.35)  # knock the corners off
        n = noise.noise(p * 2.2 + off)
        p *= 1.0 + 0.22 * n
        p += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * 0.03
        v.co = Vector((p.x * size[0], p.y * size[1], p.z * size[2]))
    bmesh.ops.rotate(bm, verts=bm.verts[:], cent=(0, 0, 0),
                     matrix=Euler([math.radians(a) for a in rot]).to_matrix())
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(center))
    me = bpy.data.meshes.new(f"rock_{bone}")
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = False
    me.materials.append(STONE)
    # vertex colour: grey-brown stone, darker underneath, moss on top faces
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    base = Vector((0.30, 0.28, 0.25)) * tint * rng.uniform(0.85, 1.12)
    for poly in me.polygons:
        nz = poly.normal.z
        c = base * (0.75 + 0.25 * max(-1, min(1, nz)) + rng.uniform(-0.05, 0.05))
        if mossy and nz > 0.72 and rng.random() < 0.65:
            c = Vector((0.16, 0.24, 0.10)) * rng.uniform(0.8, 1.2)
        for li in poly.loop_indices:
            col.data[li].color = (c.x, c.y, c.z, 1)
    add_part(me, bone)

def orb(bone, center, r):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=r)
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(center))
    me = bpy.data.meshes.new(f"orb_{bone}")
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = True
    me.materials.append(GLOW)
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for d in col.data:
        d.color = (1, 0.5, 0.1, 1)
    add_part(me, bone)

def add_part(me, bone):
    ob = bpy.data.objects.new(me.name, me)
    scene.collection.objects.link(ob)
    vg = ob.vertex_groups.new(name=bone)
    vg.add(list(range(len(me.vertices))), 1.0, "REPLACE")
    parts.append(ob)

# torso
rock("chest", (0, 0.05, 2.62), (1.75, 1.1, 0.95), 1)
rock("chest", (0, 0.32, 3.08), (1.3, 0.8, 0.5), 2, rot=(10, 0, 0))
rock("chest", (0.42, -0.5, 2.62), (0.72, 0.32, 0.75), 3, rot=(0, 0, -8))
rock("chest", (-0.42, -0.5, 2.62), (0.72, 0.32, 0.75), 4, rot=(0, 0, 8))
orb("chest", (0, -0.5, 2.6), 0.2)                    # the core
rock("spine", (0, 0, 2.0), (1.1, 0.85, 0.55), 5)
rock("spine", (0.25, -0.35, 1.95), (0.45, 0.3, 0.35), 6, tint=0.9)
rock("hips", (0, 0.02, 1.5), (1.2, 0.85, 0.45), 7)
# head: sunk forward between the shoulders
rock("head", (0, -0.28, 3.25), (0.62, 0.6, 0.5), 8)
rock("head", (0, -0.55, 3.38), (0.66, 0.2, 0.14), 9, tint=0.85, mossy=False)
orb("head", (0.14, -0.58, 3.25), 0.055)
orb("head", (-0.14, -0.58, 3.25), 0.055)

for s, sx in (("L", 1), ("R", -1)):
    X = lambda x: x * sx
    rot = lambda r: (r[0], -r[1] * sx if sx < 0 else r[1], -r[2] if sx < 0 else r[2])
    seed = 10 if s == "L" else 40
    rock(f"shoulder.{s}", (X(1.0), 0, 3.0), (0.8, 0.85, 0.62), seed + 1, rot=rot((0, 15, 0)))
    rock(f"shoulder.{s}", (X(1.2), 0.1, 3.25), (0.35, 0.3, 0.4), seed + 2, rot=rot((0, -20, 0)), tint=0.85)
    orb(f"shoulder.{s}", (X(0.95), 0, 2.82), 0.16)
    rock(f"upper_arm.{s}", (X(1.05), 0, 2.4), (0.52, 0.52, 0.78), seed + 3)
    orb(f"upper_arm.{s}", (X(1.12), 0, 1.95), 0.15)
    rock(f"forearm.{s}", (X(1.17), -0.04, 1.5), (0.64, 0.64, 0.85), seed + 4)
    rock(f"forearm.{s}", (X(1.32), 0.05, 1.6), (0.3, 0.35, 0.5), seed + 5, tint=0.9)
    orb(f"forearm.{s}", (X(1.2), -0.08, 1.06), 0.13)
    rock(f"hand.{s}", (X(1.2), -0.1, 0.75), (0.72, 0.72, 0.56), seed + 6)
    rock(f"hand.{s}", (X(1.2), -0.36, 0.62), (0.62, 0.3, 0.26), seed + 7, tint=0.85, mossy=False)
    orb(f"hips", (X(0.45), 0, 1.33), 0.13)
    rock(f"thigh.{s}", (X(0.5), 0, 1.05), (0.52, 0.56, 0.52), seed + 8)
    orb(f"thigh.{s}", (X(0.5), 0, 0.78), 0.12)
    rock(f"shin.{s}", (X(0.5), 0, 0.5), (0.56, 0.6, 0.52), seed + 9)
    rock(f"foot.{s}", (X(0.5), -0.17, 0.12), (0.62, 0.85, 0.26), seed + 10, mossy=False)

# join into one skinned mesh
bpy.ops.object.select_all(action="DESELECT")
for ob in parts:
    ob.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.join()
golem = bpy.context.active_object
golem.name = golem.data.name = "Golem"
golem.parent = arm
mod = golem.modifiers.new("Armature", "ARMATURE")
mod.object = arm

# ---------------------------------------------------------------- posing
# A pose maps bone -> {"rot": (x, y, z) degrees, "loc": (x, y, z) metres}, both in
# ARMATURE axes relative to the parent's posed frame. Conventions (front is -Y):
#   X rot: upward bones pitch forward with +, downward bones (limbs) swing forward with -
#   Y rot: left limbs raise sideways with -, right limbs with +
#   Z rot: + turns the torso to its own left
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

BASE = mirror({
    "hips": {"loc": (0, 0, -0.06)},
    "spine": {"rot": (4, 0, 0)},
    "chest": {"rot": (8, 0, 0)},
    "head": {"rot": (-12, 0, 0)},
    "upper_arm.L": {"rot": (-8, -6, 0)},
    "forearm.L": {"rot": (-18, 0, 0)},
    "hand.L": {"rot": (-5, 0, 0)},
    "thigh.L": {"rot": (-10, -3, 0)},
    "shin.L": {"rot": (14, 0, 0)},
    "foot.L": {"rot": (-4, 0, 0)},
})

def apply_pose(pose, frame, interp=None, easing=None):
    for pb in arm.pose.bones:
        spec = pose.get(pb.name, {})
        r = [math.radians(a) for a in spec.get("rot", (0, 0, 0))]
        q_arm = Euler(r, "XYZ").to_quaternion()
        R = pb.bone.matrix_local.to_quaternion()
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = R.inverted() @ q_arm @ R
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
        frame, pose = k[0], k[1]
        interp = k[2] if len(k) > 2 else None
        easing = k[3] if len(k) > 3 else None
        apply_pose(pose, frame, interp, easing)
    return act

def tweak(pose, **bones):
    """Copy pose, overriding/adding bones. Use L_/R_ prefixes for sides."""
    out = dict(pose)
    for k, v in bones.items():
        k = k.replace("_L", ".L").replace("_R", ".R")
        out[k] = v
    return out

# --- idle: slow breathing, 2 s loop
idle_up = tweak(BASE,
    hips={"loc": (0, 0, -0.03)}, chest={"rot": (5, 0, 0)}, head={"rot": (-9, 0, 0)},
    upper_arm_L={"rot": (-6, -9, 0)}, upper_arm_R={"rot": (-6, 9, 0)},
    forearm_L={"rot": (-22, 0, 0)}, forearm_R={"rot": (-22, 0, 0)})
make_action("Idle", [(0, BASE), (30, idle_up), (60, BASE)])

# --- walk: heavy stomp in place, 1.2 s loop
def walk_contact(lead):  # lead foot forward, just landed
    o = "R" if lead == "L" else "L"
    sgn = 1 if lead == "L" else -1
    p = dict(BASE)
    p.update({
        "hips": {"loc": (0, 0, -0.16), "rot": (0, -3 * sgn, 7 * sgn)},
        "spine": {"rot": (6, 0, -3 * sgn)},
        "chest": {"rot": (10, 2 * sgn, -6 * sgn)},
        "head": {"rot": (-14, 0, 3 * sgn)},
        f"thigh.{lead}": {"rot": (-30, 0, 0)},
        f"shin.{lead}": {"rot": (8, 0, 0)},
        f"foot.{lead}": {"rot": (22, 0, 0)},
        f"thigh.{o}": {"rot": (18, 0, 0)},
        f"shin.{o}": {"rot": (22, 0, 0)},
        f"foot.{o}": {"rot": (-10, 0, 0)},
        f"upper_arm.{o}": {"rot": (-24, 6 * sgn, 0)},
        f"forearm.{o}": {"rot": (-24, 0, 0)},
        f"upper_arm.{lead}": {"rot": (14, -6 * sgn, 0)},
        f"forearm.{lead}": {"rot": (-12, 0, 0)},
    })
    return p

def walk_pass(stance):  # stance leg under body, other leg swinging through high
    o = "R" if stance == "L" else "L"
    sgn = 1 if stance == "L" else -1
    p = dict(BASE)
    p.update({
        "hips": {"loc": (0.06 * sgn, 0, 0.0), "rot": (0, 5 * sgn, 0)},
        "chest": {"rot": (7, -3 * sgn, 0)},
        f"thigh.{stance}": {"rot": (-2, 0, 0)},
        f"shin.{stance}": {"rot": (2, 0, 0)},
        f"foot.{stance}": {"rot": (0, 0, 0)},
        f"thigh.{o}": {"rot": (-28, 0, 0)},
        f"shin.{o}": {"rot": (55, 0, 0)},
        f"foot.{o}": {"rot": (-20, 0, 0)},
    })
    return p

make_action("Walk", [
    (0, walk_contact("L")), (9, walk_pass("L")),
    (18, walk_contact("R")), (27, walk_pass("R")), (36, walk_contact("L"))])

# --- overhead two-handed slam, 3 s
slam_dip = tweak(BASE, hips={"loc": (0, 0, -0.18)}, chest={"rot": (16, 0, 0)},
                 upper_arm_L={"rot": (-25, -4, 0)}, upper_arm_R={"rot": (-25, 4, 0)})
slam_dip = merge(slam_dip, mirror({"thigh.L": {"rot": (-22, -3, 0)}, "shin.L": {"rot": (32, 0, 0)},
                                   "foot.L": {"rot": (-10, 0, 0)},
                                   "upper_arm.L": {"rot": (-25, -4, 0)}, "forearm.L": {"rot": (-25, 0, 0)}}))
slam_up = merge(BASE, mirror({
    "hips": {"loc": (0, 0.05, 0.02)},
    "spine": {"rot": (-8, 0, 0)},
    "chest": {"rot": (-18, 0, 0)},
    "head": {"rot": (-10, 0, 0)},
    "upper_arm.L": {"rot": (-152, -14, 0)},
    "forearm.L": {"rot": (-35, 0, 0)},
    "hand.L": {"rot": (-15, 0, 0)},
    "thigh.L": {"rot": (-6, -3, 0)}, "shin.L": {"rot": (6, 0, 0)}, "foot.L": {"rot": (0, 0, 0)},
}))
slam_up2 = merge(slam_up, {"chest": {"rot": (-21, 0, 0)}, "hips": {"loc": (0, 0.06, 0.04)}})
slam_hit = merge(BASE, mirror({
    "hips": {"loc": (0, 0.15, -0.56)},
    "spine": {"rot": (22, 0, 0)},
    "chest": {"rot": (42, 0, 0)},
    "head": {"rot": (-42, 0, 0)},
    "upper_arm.L": {"rot": (-102, -8, 0)},
    "forearm.L": {"rot": (-10, 0, 0)},
    "hand.L": {"rot": (15, 0, 0)},
    "thigh.L": {"rot": (-55, -6, 0)}, "shin.L": {"rot": (72, 0, 0)}, "foot.L": {"rot": (-17, 0, 0)},
}))
slam_bounce = merge(slam_hit, {"chest": {"rot": (38, 0, 0)}, "hips": {"loc": (0, 0.15, -0.44)}})
slam_heave = merge(slam_hit, {"chest": {"rot": (40, 0, 0)}, "hips": {"loc": (0, 0.15, -0.47)}})
make_action("Slam", [
    (0, BASE), (10, slam_dip), (32, slam_up), (40, slam_up2, "EXPO", "EASE_IN"),
    (46, slam_hit), (49, slam_bounce), (68, slam_heave), (90, BASE)])

# --- right-arm horizontal sweep, 2.4 s
sweep_legs = mirror({"thigh.L": {"rot": (-22, -6, 0)}, "shin.L": {"rot": (34, 0, 0)},
                     "foot.L": {"rot": (-12, 0, 0)}})
sweep_wind = merge(BASE, sweep_legs, {
    "hips": {"loc": (0, 0, -0.3), "rot": (0, 0, -12)},
    "spine": {"rot": (4, 0, -18)},
    "chest": {"rot": (6, -6, -42)},
    "head": {"rot": (-12, 0, 40)},
    "upper_arm.R": {"rot": (25, 55, 0)},
    "forearm.R": {"rot": (-25, 0, 0)},
    "hand.R": {"rot": (0, 0, 0)},
    "upper_arm.L": {"rot": (-45, -10, 0)},
    "forearm.L": {"rot": (-30, 0, 0)},
})
sweep_wind2 = merge(sweep_wind, {"chest": {"rot": (6, -7, -48)}})
sweep_hit = merge(BASE, sweep_legs, {
    "hips": {"loc": (0, 0, -0.32), "rot": (0, 0, 12)},
    "spine": {"rot": (10, 0, 20)},
    "chest": {"rot": (16, 6, 50)},
    "head": {"rot": (-12, 0, -45)},
    "upper_arm.R": {"rot": (-25, 48, 0)},
    "forearm.R": {"rot": (-15, 0, 0)},
    "upper_arm.L": {"rot": (20, -12, 0)},
    "forearm.L": {"rot": (-20, 0, 0)},
})
sweep_follow = merge(sweep_hit, {
    "chest": {"rot": (18, 8, 62)},
    "head": {"rot": (-12, 0, -50)},
    "upper_arm.R": {"rot": (-55, 42, 0)},
    "forearm.R": {"rot": (-25, 0, 0)},
})
make_action("Sweep", [
    (0, BASE), (24, sweep_wind), (32, sweep_wind2, "CUBIC", "EASE_IN"),
    (40, sweep_hit), (46, sweep_follow), (72, BASE)])

# --- poise break: reels back, drops to one knee with the core exposed, rises. ~4.2 s
# frames 16-100 are the critical-hit window (the game reads this from golem.gd)
stag_reel = merge(BASE, mirror({
    "hips": {"loc": (0, 0.15, -0.1)},
    "spine": {"rot": (-8, 0, 0)},
    "chest": {"rot": (-16, 0, 0)},
    "head": {"rot": (8, 0, 0)},
    "upper_arm.L": {"rot": (-20, -35, 0)},
    "forearm.L": {"rot": (-30, 0, 0)},
}))
kneel = merge(BASE, {
    "hips": {"loc": (0, 0.05, -0.72)},
    "spine": {"rot": (22, 0, 0)},
    "chest": {"rot": (26, 0, 4)},
    "head": {"rot": (6, 0, 0)},
    # left foot planted forward, right knee on the ground
    "thigh.L": {"rot": (-82, -4, 0)}, "shin.L": {"rot": (84, 0, 0)}, "foot.L": {"rot": (-2, 0, 0)},
    "thigh.R": {"rot": (6, 4, 0)}, "shin.R": {"rot": (88, 0, 0)}, "foot.R": {"rot": (-55, 0, 0)},
    # arms hang, knuckles near the ground
    "upper_arm.L": {"rot": (-44, -10, 0)}, "forearm.L": {"rot": (-12, 0, 0)}, "hand.L": {"rot": (10, 0, 0)},
    "upper_arm.R": {"rot": (-40, 12, 0)}, "forearm.R": {"rot": (-16, 0, 0)}, "hand.R": {"rot": (10, 0, 0)},
})
kneel_breath = merge(kneel, {"hips": {"loc": (0, 0.05, -0.68)}, "chest": {"rot": (22, 0, 3)},
                             "head": {"rot": (2, 0, 0)}})
rising = merge(BASE, mirror({
    "hips": {"loc": (0, 0.05, -0.35)},
    "spine": {"rot": (14, 0, 0)},
    "chest": {"rot": (18, 0, 0)},
    "thigh.L": {"rot": (-40, -4, 0)}, "shin.L": {"rot": (50, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)},
    "upper_arm.L": {"rot": (-25, -8, 0)}, "forearm.L": {"rot": (-20, 0, 0)},
}))
make_action("Stagger", [
    (0, BASE), (6, stag_reel), (16, kneel, "BOUNCE", "EASE_OUT"), (40, kneel_breath), (64, kneel),
    (88, kneel_breath), (100, kneel), (114, rising), (126, BASE)])

def flip(pose):
    """Swap left and right: the same move with the other arm."""
    out = {}
    for k, v in pose.items():
        r = v.get("rot", (0, 0, 0))
        l = v.get("loc", (0, 0, 0))
        if k.endswith(".L"):
            k = k[:-2] + ".R"
        elif k.endswith(".R"):
            k = k[:-2] + ".L"
        out[k] = {"rot": (r[0], -r[1], -r[2]), "loc": (-l[0], l[1], l[2])}
    return out

# --- backhand: the sweep mirrored, left arm swinging right to left. Same timings as Sweep,
# so it chains straight off the end of one.
make_action("SweepBack", [
    (0, BASE), (24, flip(sweep_wind)), (32, flip(sweep_wind2), "CUBIC", "EASE_IN"),
    (40, flip(sweep_hit)), (46, flip(sweep_follow)), (72, BASE)])

# --- stomp: raises the right foot and stamps, a shockwave all round (impact f22, ~2 s)
stomp_up = merge(BASE, mirror({"upper_arm.L": {"rot": (-30, -35, 0)}, "forearm.L": {"rot": (-40, 0, 0)}}), {
    "hips": {"loc": (0.12, 0, 0.08)},
    "spine": {"rot": (-4, 4, 0)}, "chest": {"rot": (-8, 6, 0)}, "head": {"rot": (-6, 0, 0)},
    "thigh.R": {"rot": (-78, 4, 0)}, "shin.R": {"rot": (72, 0, 0)}, "foot.R": {"rot": (6, 0, 0)},
    "thigh.L": {"rot": (-6, -4, 0)}, "shin.L": {"rot": (10, 0, 0)}, "foot.L": {"rot": (-4, 0, 0)},
})
stomp_down = merge(BASE, mirror({"upper_arm.L": {"rot": (-30, -20, 0)}, "forearm.L": {"rot": (-25, 0, 0)}}), {
    "hips": {"loc": (0.06, 0, -0.28)},
    "spine": {"rot": (12, 0, 0)}, "chest": {"rot": (20, 0, 0)}, "head": {"rot": (-24, 0, 0)},
    "thigh.R": {"rot": (-30, 6, 0)}, "shin.R": {"rot": (36, 0, 0)}, "foot.R": {"rot": (-6, 0, 0)},
    "thigh.L": {"rot": (-30, -6, 0)}, "shin.L": {"rot": (40, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)},
})
make_action("Stomp", [(0, BASE), (16, stomp_up), (20, stomp_up, "EXPO", "EASE_IN"), (23, stomp_down),
                      (34, stomp_down), (60, BASE)])

# --- charge: drops a shoulder, runs (the game moves it, f20-46), skids to a stop (~2.3 s)
lean = {"spine": {"rot": (24, 0, 0)}, "chest": {"rot": (28, 0, -10)}, "head": {"rot": (-34, 0, 8)},
        "upper_arm.R": {"rot": (-40, 25, 0)}, "forearm.R": {"rot": (-50, 0, 0)},
        "upper_arm.L": {"rot": (25, -15, 0)}, "forearm.L": {"rot": (-30, 0, 0)}}
charge_crouch = merge(BASE, mirror({"thigh.L": {"rot": (-40, -4, 0)}, "shin.L": {"rot": (55, 0, 0)},
                                    "foot.L": {"rot": (-15, 0, 0)}}), lean, {"hips": {"loc": (0, 0.1, -0.28)}})
def charge_step(p):
    q = merge(p, lean)
    q["hips"] = {"loc": (p["hips"]["loc"][0], 0, p["hips"]["loc"][2] - 0.15), "rot": p["hips"].get("rot", (0, 0, 0))}
    return q
charge_skid = merge(BASE, mirror({"thigh.L": {"rot": (-45, -6, 0)}, "shin.L": {"rot": (60, 0, 0)},
                                  "foot.L": {"rot": (-15, 0, 0)}}),
                    {"hips": {"loc": (0, 0.2, -0.32)}, "spine": {"rot": (4, 0, 0)}, "chest": {"rot": (2, 0, 0)},
                     "upper_arm.R": {"rot": (-30, 30, 0)}, "upper_arm.L": {"rot": (-30, -30, 0)}})
make_action("Charge", [
    (0, BASE), (16, charge_crouch), (20, charge_step(walk_contact("L"))), (26, charge_step(walk_pass("L"))),
    (32, charge_step(walk_contact("R"))), (38, charge_step(walk_pass("R"))), (44, charge_step(walk_contact("L"))),
    (50, charge_skid), (58, charge_skid), (70, BASE)])

# --- core burst (phase two): gathers its arms over the glowing core, then throws them wide
# and the core erupts all round it (release f42, ~2.7 s)
gather = merge(BASE, mirror({
    "hips": {"loc": (0, 0, -0.22)},
    "spine": {"rot": (18, 0, 0)}, "chest": {"rot": (24, 0, 0)}, "head": {"rot": (-10, 0, 0)},
    "upper_arm.L": {"rot": (-55, 0, -40)}, "forearm.L": {"rot": (-70, 0, 0)},
    "thigh.L": {"rot": (-30, -6, 0)}, "shin.L": {"rot": (42, 0, 0)}, "foot.L": {"rot": (-12, 0, 0)},
}))
gather2 = merge(gather, {"chest": {"rot": (28, 0, 0)}, "hips": {"loc": (0, 0, -0.26)}})
release = merge(BASE, mirror({
    "hips": {"loc": (0, 0.05, 0.04)},
    "spine": {"rot": (-10, 0, 0)}, "chest": {"rot": (-22, 0, 0)}, "head": {"rot": (-24, 0, 0)},
    "upper_arm.L": {"rot": (-40, -85, 0)}, "forearm.L": {"rot": (-15, 0, 0)},
    "thigh.L": {"rot": (-10, -8, 0)}, "shin.L": {"rot": (12, 0, 0)}, "foot.L": {"rot": (-2, 0, 0)},
}))
make_action("Burst", [(0, BASE), (24, gather), (38, gather2), (42, release, "EXPO", "EASE_OUT"), (56, release), (80, BASE)])

# --- roar (phase transition, ~2.5 s): rears up, arms wide, shakes
roar_up = merge(release, {"head": {"rot": (-34, 0, 0)}, "chest": {"rot": (-26, 0, 0)}})
roar_shake = merge(roar_up, {"chest": {"rot": (-22, 3, 0)}, "head": {"rot": (-30, 0, 4)}})
make_action("Roar", [(0, BASE), (12, merge(gather, {})), (30, roar_up, "BACK", "EASE_OUT"), (38, roar_shake), (46, roar_up),
                     (54, roar_shake), (60, roar_up), (75, BASE)])

arm.animation_data.action = bpy.data.actions["Idle"]

# ---------------------------------------------------------------- export
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
golem.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=os.path.join(OUT, "golem.glb"), export_format="GLB",
    use_selection=True, export_animation_mode="ACTIONS",
    export_apply=False, export_yup=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "golem.blend"))
print("BONES", len(arm_data.bones), "VERTS", len(golem.data.vertices),
      "TRIS", sum(len(p.vertices) - 2 for p in golem.data.polygons))
print("ACTIONS", [(a.name, tuple(a.frame_range)) for a in bpy.data.actions])
