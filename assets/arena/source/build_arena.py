"""Build the arena's architecture pieces in Blender (run headless).

blender -b -P build_arena.py -- OUT_DIR      -> OUT_DIR/arena.glb

Each piece is its own mesh object, placed by scripts/arena.gd. Dimensions are in metres,
Z up (Y up in Godot). No UVs or colours: the game gives the stone a triplanar material.

  steps        three stone steps rising from the plaza edge (r 22.5) to a platform (r 28.5)
  column       plinth, fluted shaft and capital, standing on the platform (base at z 0)
  column_broken  the same, snapped off part way up
  lintel       a curved beam spanning one 22.5 degree bay between columns at r 25.4
  parapet      a low wall ring with a coping, round the platform's outer edge
  brazier      a pedestal and bronze bowl (the bowl is a separate object: brazier_bowl)
  spire        a distant gothic tower, 1 m footprint and 1 m tall before scaling
  rubble       a few broken drums lying about
"""
import bpy, bmesh, math, os, random, sys
from mathutils import Vector, Matrix

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp/arena"
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

PLAZA_R = 22.5
STEP_DEPTH = 1.0
STEP_RISE = 0.3
PLATFORM_R = 28.5
COLUMN_R = 25.4
BAYS = 16


def new_object(name, bm):
    me = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])  # the ring walls are built in mixed winding
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    return ob


def annulus(bm, r0, r1, z0, z1, segments=128, a0=0.0, a1=math.tau):
    """A ring (or a sector of one) with flat top and bottom and both curved walls."""
    full = abs((a1 - a0) - math.tau) < 1e-6
    n = segments if full else max(2, int(segments * (a1 - a0) / math.tau))
    rings = []
    for r, z in ((r0, z0), (r1, z0), (r1, z1), (r0, z1)):
        ring = []
        for i in range(n if full else n + 1):
            a = a0 + (a1 - a0) * i / n
            ring.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, z)))
        rings.append(ring)
    count = len(rings[0])
    for k in range(4):
        ra, rb = rings[k], rings[(k + 1) % 4]
        for i in range(count if full else count - 1):
            j = (i + 1) % count
            bm.faces.new((ra[i], ra[j], rb[j], rb[i]))
    if not full:
        for i in (0, count - 1):
            face = [rings[k][i] for k in range(4)]
            bm.faces.new(face if i else list(reversed(face)))


def cylinder(bm, r, z0, z1, segments=16, r_top=None, flutes=0):
    r_top = r if r_top is None else r_top
    bottom, top = [], []
    for i in range(segments):
        a = math.tau * i / segments
        k = 0.93 if flutes and i % 2 else 1.0  # alternate radii make the flutes
        bottom.append(bm.verts.new((math.cos(a) * r * k, math.sin(a) * r * k, z0)))
        top.append(bm.verts.new((math.cos(a) * r_top * k, math.sin(a) * r_top * k, z1)))
    for i in range(segments):
        j = (i + 1) % segments
        bm.faces.new((bottom[i], bottom[j], top[j], top[i]))
    bm.faces.new(list(reversed(bottom)))
    bm.faces.new(top)


def box(bm, center, size, taper=1.0):
    t = bmesh.new()
    bmesh.ops.create_cube(t, size=1.0)
    for v in t.verts:
        k = taper if v.co.z > 0 else 1.0
        v.co = Vector((v.co.x * size[0] * k + center[0], v.co.y * size[1] * k + center[1], v.co.z * size[2] + center[2]))
    me = bpy.data.meshes.new("tmp")
    t.to_mesh(me)
    t.free()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)


# steps up to the platform
bm = bmesh.new()
for i in range(3):
    r0 = PLAZA_R + i * STEP_DEPTH
    r1 = PLATFORM_R if i == 2 else r0 + STEP_DEPTH
    annulus(bm, r0, r1, -0.2, STEP_RISE * (i + 1))
new_object("steps", bm)

# columns (stand at z 0 on the platform; arena.gd lifts them onto it)
def column(bm, height):
    box(bm, (0, 0, 0.2), (1.25, 1.25, 0.4))
    box(bm, (0, 0, 0.47), (1.05, 1.05, 0.14))
    cylinder(bm, 0.44, 0.54, 0.54 + height, segments=24, r_top=0.4, flutes=True)
    return 0.54 + height

bm = bmesh.new()
top = column(bm, 6.0)
cylinder(bm, 0.42, top, top + 0.12, segments=24)
box(bm, (0, 0, top + 0.32), (0.9, 0.9, 0.3), taper=1.35)
box(bm, (0, 0, top + 0.6), (1.3, 1.3, 0.26))
new_object("column", bm)

bm = bmesh.new()
top = column(bm, 2.6)
# a jagged break: a few offset chunks on the stump
for i, (dx, dy, h) in enumerate([(0.1, 0.05, 0.35), (-0.12, 0.08, 0.22), (0.02, -0.14, 0.5)]):
    box(bm, (dx, dy, top + h / 2), (0.36, 0.3, h), taper=0.6)
new_object("column_broken", bm)

# lintel: one bay, from angle 0 to 22.5 degrees, a little past each column centre
bm = bmesh.new()
bay = math.tau / BAYS
annulus(bm, COLUMN_R - 0.62, COLUMN_R + 0.62, 0.0, 0.85, segments=256, a0=-0.012, a1=bay + 0.012)
annulus(bm, COLUMN_R - 0.7, COLUMN_R + 0.7, 0.85, 1.0, segments=256, a0=-0.012, a1=bay + 0.012)
new_object("lintel", bm)

# parapet round the outer edge of the platform
bm = bmesh.new()
annulus(bm, PLATFORM_R - 0.6, PLATFORM_R, 0.0, 1.1)
annulus(bm, PLATFORM_R - 0.7, PLATFORM_R + 0.08, 1.1, 1.28)
new_object("parapet", bm)

# brazier: pedestal and bowl
bm = bmesh.new()
box(bm, (0, 0, 0.12), (0.7, 0.7, 0.24))
cylinder(bm, 0.16, 0.24, 1.05, segments=8, r_top=0.12)
new_object("brazier", bm)
bm = bmesh.new()
cylinder(bm, 0.2, 1.0, 1.12, segments=16, r_top=0.42)
cylinder(bm, 0.42, 1.12, 1.3, segments=16, r_top=0.48)
new_object("brazier_bowl", bm)

# a distant gothic spire: tower, buttresses, steep roof
bm = bmesh.new()
box(bm, (0, 0, 0.35), (1.0, 1.0, 0.7))
box(bm, (0, 0, 0.75), (0.8, 0.8, 0.1))
for dx, dy in ((0.55, 0), (-0.55, 0), (0, 0.55), (0, -0.55)):
    box(bm, (dx, dy, 0.25), (0.12 if dx else 0.3, 0.3 if dx else 0.12, 0.5), taper=0.3)
box(bm, (0, 0, 0.9), (0.62, 0.62, 0.2), taper=0.02)
new_object("spire", bm)

# rubble: fallen drums and blocks
bm = bmesh.new()
rng = random.Random(4)
for i in range(5):
    t = bmesh.new()
    bmesh.ops.create_cone(t, cap_ends=True, segments=12, radius1=0.42, radius2=0.42, depth=rng.uniform(0.5, 0.9))
    rot = Matrix.Rotation(math.radians(90), 4, "X") @ Matrix.Rotation(rng.uniform(0, 6.28), 4, "Z")
    bmesh.ops.transform(t, matrix=rot, verts=t.verts[:])
    bmesh.ops.translate(t, verts=t.verts[:], vec=Vector((rng.uniform(-1.6, 1.6), rng.uniform(-1.2, 1.2), 0.42)))
    me = bpy.data.meshes.new("tmp")
    t.to_mesh(me)
    t.free()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)
box(bm, (0.9, -0.8, 0.15), (0.7, 0.5, 0.3))
new_object("rubble", bm)

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "arena.glb"), export_format="GLB", use_selection=True,
                          export_yup=True, export_materials="NONE")
print("ARENA", [(o.name, len(o.data.polygons)) for o in scene.objects])
