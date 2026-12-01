"""Build a rigged, animated stone golem in Blender (run headless).

blender -b -P build_golem.py -- OUT_DIR

Character faces -Y (Blender front), Z up. Left side = +X.
Body is made of rocks, each rigidly bound (weight 1.0) to one bone, so the
mesh never smears; glowing orbs sit in the joints to hide the gaps. Each rock is a
noise-displaced cube with a few flat chisel cuts, coloured per corner (darker low down,
mottled, moss in patches on top). Glowing crystals on the back share the core's
material, so the game's phase-two glow lights them too.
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

MOSS = Vector((0.16, 0.24, 0.10))

def rock(bone, center, size, seed, rot=(0, 0, 0), tint=1.0, mossy=True, cuts=None):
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
        v.co = p
    # chisel cuts: slice a few flat faces off, like split stone
    for _ in range(rng.randint(1, 3) if cuts is None else cuts):
        nrm = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.4, 1))).normalized()
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=nrm * rng.uniform(0.4, 0.5), plane_no=nrm, clear_outer=True)
        bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    bmesh.ops.rotate(bm, verts=bm.verts[:], cent=(0, 0, 0),
                     matrix=Euler([math.radians(a) for a in rot]).to_matrix())
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(center))
    me = bpy.data.meshes.new(f"rock_{bone}")
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = False
    me.materials.append(STONE)
    # vertex colour, per corner: grey-brown stone, darker toward the rock's underside,
    # mottled by noise, with moss in patches on the upward faces
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    base = Vector((0.30, 0.28, 0.25)) * tint * rng.uniform(0.88, 1.1)
    zs = [v.co.z for v in me.vertices]
    z0, z1 = min(zs), max(zs)
    off2 = off + Vector((37.0, 11.0, 5.0))
    for poly in me.polygons:
        nz = max(-1.0, min(1.0, poly.normal.z))
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            mott = noise.noise(co * 1.8 + off)
            h = (co.z - z0) / max(z1 - z0, 1e-4)
            c = base * (0.6 + 0.4 * h) * (0.92 + 0.22 * mott) * (0.82 + 0.18 * nz)
            if mossy and nz > 0.45:
                m = (nz - 0.45) * 2.5 * (0.55 + noise.noise(co * 2.6 + off2))
                c = c.lerp(MOSS * (0.85 + 0.3 * mott), max(0.0, min(1.0, m)))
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

def crystal(bone, base, direction, length, r):
    """A glowing six-sided crystal growing out of the rock along `direction`."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=r, radius2=r * 0.75, depth=length * 0.7)
    tip = bmesh.new()
    bmesh.ops.create_cone(tip, cap_ends=True, segments=6, radius1=r * 0.75, radius2=0.0, depth=length * 0.3)
    bmesh.ops.translate(tip, verts=tip.verts[:], vec=(0, 0, length * 0.5))
    tmp = bpy.data.meshes.new("tmp")
    tip.to_mesh(tmp)
    tip.free()
    bm.from_mesh(tmp)
    bpy.data.meshes.remove(tmp)
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=(0, 0, length * 0.35))  # base at the origin
    q = Vector(direction).normalized().to_track_quat("Z", "Y")
    bmesh.ops.rotate(bm, verts=bm.verts[:], cent=(0, 0, 0), matrix=q.to_matrix())
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(base))
    me = bpy.data.meshes.new(f"crystal_{bone}")
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = False
    me.materials.append(GLOW)
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for d in col.data:
        d.color = (1, 0.5, 0.1, 1)
    add_part(me, bone)

def strand(bone, top, length, width, seed, sway=(0.0, 0.0)):
    """A hanging vine or beard of moss: a few thin, slightly kinked segments, darker at the tip."""
    rng = random.Random(seed)
    bm = bmesh.new()
    p = Vector(top)
    n = 4
    for i in range(n):
        seg_len = length / n
        nxt = p + Vector((sway[0] * seg_len + rng.uniform(-0.03, 0.03), sway[1] * seg_len + rng.uniform(-0.03, 0.03), -seg_len))
        c = bmesh.ops.create_cube(bm, size=1.0)
        vs = c["verts"]
        w = width * (1.0 - 0.15 * i)
        for v in vs:
            v.co = Vector((v.co.x * w, v.co.y * w * 0.5, v.co.z * seg_len * 1.1))
        mid = (p + nxt) * 0.5
        q = (nxt - p).normalized().to_track_quat("Z", "Y")
        bmesh.ops.rotate(bm, verts=vs, cent=(0, 0, 0), matrix=q.to_matrix())
        bmesh.ops.translate(bm, verts=vs, vec=mid)
        p = nxt
    me = bpy.data.meshes.new(f"strand_{bone}")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(STONE)
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    zs = [v.co.z for v in me.vertices]
    z0, z1 = min(zs), max(zs)
    for poly in me.polygons:
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            h = (co.z - z0) / max(z1 - z0, 1e-4)
            c = MOSS * (0.55 + 0.45 * h)
            col.data[li].color = (c.x, c.y, c.z, 1)
    add_part(me, bone)

def rune(bone, center, size, rot=(0, 0, 0)):
    """A glowing crack carved into the stone; it shares the core's material, so it flares with the tell."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    bmesh.ops.rotate(bm, verts=bm.verts[:], cent=(0, 0, 0), matrix=Euler([math.radians(a) for a in rot]).to_matrix())
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(center))
    me = bpy.data.meshes.new(f"rune_{bone}")
    bm.to_mesh(me)
    bm.free()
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
rock("head", (0, -0.42, 3.04), (0.5, 0.32, 0.16), 64, tint=0.8, mossy=False)  # jaw
# a ridge of rock down the back, with crystals growing out of it
rock("chest", (0, 0.58, 2.72), (0.62, 0.36, 0.55), 60, rot=(-10, 0, 0))
rock("chest", (0.42, 0.5, 3.02), (0.36, 0.3, 0.34), 61, tint=0.92)
rock("chest", (-0.44, 0.5, 2.98), (0.34, 0.3, 0.32), 62, tint=0.9)
rock("spine", (0, 0.45, 2.05), (0.52, 0.3, 0.42), 63, tint=0.95)
crystal("chest", (0.18, 0.66, 2.86), (0.3, 0.7, 1.0), 0.6, 0.09)
crystal("chest", (-0.26, 0.64, 2.78), (-0.45, 0.55, 1.0), 0.48, 0.08)
crystal("chest", (0.02, 0.74, 2.56), (0.05, 1.0, 0.45), 0.36, 0.065)
crystal("spine", (0.18, 0.56, 2.08), (0.35, 1.0, 0.25), 0.3, 0.055)
# the detail pass: more crystals, runes carved round the core, and moss hanging off it
crystal("chest", (-0.05, 0.6, 3.12), (-0.1, 0.5, 1.0), 0.42, 0.07)
crystal("chest", (0.38, 0.62, 2.62), (0.6, 0.9, 0.3), 0.3, 0.055)
crystal("head", (0.18, -0.05, 3.48), (0.35, 0.4, 1.0), 0.26, 0.05)
crystal("hips", (-0.35, 0.4, 1.55), (-0.6, 0.9, 0.2), 0.28, 0.05)
for sx in (1, -1):
    rune("chest", (0.42 * sx, -0.7, 2.72), (0.028, 0.1, 0.36), rot=(0, 0, 12 * sx))
    rune("chest", (0.36 * sx, -0.69, 2.45), (0.2, 0.1, 0.026), rot=(0, 0, -20 * sx))
    rune("chest", (0.22 * sx, -0.62, 2.95), (0.16, 0.1, 0.024), rot=(0, 0, 30 * sx))
rune("spine", (0, -0.44, 2.0), (0.42, 0.1, 0.026), rot=(0, 0, 6))
rune("head", (0, -0.66, 3.43), (0.3, 0.06, 0.025))
strand("chest", (0.55, -0.45, 2.3), 0.6, 0.09, 101, sway=(0.1, -0.1))
strand("chest", (-0.3, -0.55, 2.25), 0.45, 0.08, 102, sway=(-0.05, -0.1))
strand("head", (0.05, -0.55, 3.0), 0.35, 0.1, 103)
strand("head", (-0.18, -0.5, 3.0), 0.28, 0.08, 104)
strand("hips", (0.3, -0.42, 1.35), 0.4, 0.09, 105)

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
    # knuckles and a thumb, so the hands read as fists
    for k, dx in enumerate((-0.21, -0.07, 0.07, 0.21)):
        rock(f"hand.{s}", (X(1.2 + dx), -0.38, 0.5), (0.18, 0.2, 0.18), seed + 20 + k, tint=0.88, mossy=False, cuts=1)
    rock(f"hand.{s}", (X(0.9), -0.28, 0.7), (0.17, 0.24, 0.17), seed + 25, tint=0.9, mossy=False, cuts=1)
    crystal(f"shoulder.{s}", (X(1.12), 0.22, 3.28), (0.3 * sx, 0.35, 1.0), 0.5 if s == "L" else 0.42, 0.085)
    crystal(f"forearm.{s}", (X(1.42), 0.12, 1.7), (0.8 * sx, 0.5, 0.6), 0.3, 0.05)
    rune(f"forearm.{s}", (X(1.17), -0.4, 1.5), (0.026, 0.1, 0.42), rot=(0, 0, 8 * sx))
    strand(f"shoulder.{s}", (X(1.15), -0.35, 2.85), 0.75, 0.14, seed + 30, sway=(0.05 * sx, -0.05))
    strand(f"upper_arm.{s}", (X(1.25), 0.2, 2.2), 0.55, 0.12, seed + 31, sway=(0.1 * sx, 0.1))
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

BASE = mirror({  # hunched like a great ape: knees bent, chest forward, head thrust out, fists low
    "hips": {"loc": (0, 0, -0.1)},
    "spine": {"rot": (6, 0, 0)},
    "chest": {"rot": (12, 0, 0)},
    "head": {"rot": (-18, 0, 0)},
    "upper_arm.L": {"rot": (-12, -8, 0)},
    "forearm.L": {"rot": (-20, 0, 0)},
    "hand.L": {"rot": (-6, 0, 0)},
    "thigh.L": {"rot": (-15, -4, 0)},
    "shin.L": {"rot": (22, 0, 0)},
    "foot.L": {"rot": (-7, 0, 0)},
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
    hips={"loc": (0, 0, -0.05)}, chest={"rot": (7, 0, 0)}, head={"rot": (-14, 0, 0)},
    upper_arm_L={"rot": (-6, -9, 0)}, upper_arm_R={"rot": (-6, 9, 0)},
    forearm_L={"rot": (-22, 0, 0)}, forearm_R={"rot": (-22, 0, 0)})
# shifts its weight and looks from side to side, one fist flexing: 5 s loop
idle_left = tweak(BASE,
    hips={"loc": (0, 0, -0.07)}, spine={"rot": (4, -3, 2)}, chest={"rot": (7, -2, 6)}, head={"rot": (-11, 0, -12)},
    upper_arm_L={"rot": (-11, -5, 0)}, forearm_L={"rot": (-28, 0, 0)}, hand_L={"rot": (-22, 0, 0)},
    upper_arm_R={"rot": (-5, 9, 0)}, forearm_R={"rot": (-15, 0, 0)})
idle_right = tweak(BASE,
    hips={"loc": (0, 0, -0.07)}, spine={"rot": (4, 3, -2)}, chest={"rot": (7, 2, -6)}, head={"rot": (-11, 0, 13)},
    upper_arm_R={"rot": (-11, 5, 0)}, forearm_R={"rot": (-28, 0, 0)}, hand_R={"rot": (-22, 0, 0)},
    upper_arm_L={"rot": (-5, -9, 0)}, forearm_L={"rot": (-15, 0, 0)})
make_action("Idle", [(0, BASE), (30, idle_up), (60, idle_left), (90, idle_up), (120, idle_right), (150, BASE)])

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
# after the impact: a shudder through the shoulders, then it levers itself back up
slam_shake_a = merge(slam_hit, {"chest": {"rot": (40, 2, 2)}, "head": {"rot": (-40, 0, -3)}})
slam_shake_b = merge(slam_hit, {"chest": {"rot": (39, -2, -2)}, "head": {"rot": (-41, 0, 3)}})
slam_rise = merge(BASE, mirror({"hips": {"loc": (0, 0.08, -0.26)}, "spine": {"rot": (14, 0, 0)}, "chest": {"rot": (20, 0, 0)},
                                "head": {"rot": (-22, 0, 0)}, "upper_arm.L": {"rot": (-45, -8, 0)}, "forearm.L": {"rot": (-30, 0, 0)},
                                "thigh.L": {"rot": (-30, -4, 0)}, "shin.L": {"rot": (40, 0, 0)}, "foot.L": {"rot": (-10, 0, 0)}}))
make_action("Slam", [
    (0, BASE), (10, slam_dip), (32, slam_up), (40, slam_up2, "EXPO", "EASE_IN"),
    (46, slam_hit), (49, slam_bounce), (55, slam_shake_a), (61, slam_shake_b), (68, slam_heave),
    (79, slam_rise), (90, BASE)])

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
# (no extra recovery keys: the player punishes the sweep's recovery, so the arm's path back to
# rest decides what a counterattack can reach; keep it as it was)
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
# it shifts its weight onto the left leg before lifting the right
stomp_shift = merge(BASE, {"hips": {"loc": (0.1, 0, -0.1), "rot": (0, 4, 0)}, "spine": {"rot": (4, -4, 0)},
                           "chest": {"rot": (6, -5, 0)}, "thigh.L": {"rot": (-14, -6, 0)}, "shin.L": {"rot": (20, 0, 0)}})
make_action("Stomp", [(0, BASE), (7, stomp_shift), (16, stomp_up), (20, stomp_up, "EXPO", "EASE_IN"), (23, stomp_down),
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

# --- flinch (a heavy blow between its attacks): reels away from the side it was struck on, recovers (26 f).
# "FlinchR" is struck from its right: the right shoulder is driven back, so the torso turns to its right.
def flinch_keys(s):
    reel = merge(BASE, {"hips": {"loc": (0.1 * s, 0.14, -0.12)}, "spine": {"rot": (0, 0, -9 * s)},
                        "chest": {"rot": (2, 0, -22 * s)}, "head": {"rot": (-6, 0, -16 * s)},
                        ("upper_arm.R" if s > 0 else "upper_arm.L"): {"rot": (12, 22 * s, 0)},
                        ("upper_arm.L" if s > 0 else "upper_arm.R"): {"rot": (-34, -24 * s, 0)}})
    settle = merge(reel, {"chest": {"rot": (6, 0, -14 * s)}, "hips": {"loc": (0.06 * s, 0.1, -0.1)}})
    return [(0, BASE, "QUAD", "EASE_OUT"), (5, reel), (11, settle), (26, BASE)]
make_action("FlinchR", flinch_keys(1))
make_action("FlinchL", flinch_keys(-1))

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
