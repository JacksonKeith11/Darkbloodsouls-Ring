"""Build the trick weapons (both forms of each) in Blender.

blender -b -P build_weapons.py -- OUT_DIR      -> OUT_DIR/weapons.glb

Each form is its own mesh object, laid out in grip space: the grip at the origin, the
weapon running along +Z (which becomes +Y in Godot, along the knight's "sword" bone),
the blade's width along Y and its thickness along X. The game attaches the right one to
the knight's hand and swaps them when the weapon transforms.

build_knight.py imports this file to preview a weapon in the knight's hand.
"""
import bpy, bmesh, math, sys, os
from mathutils import Vector, Matrix

STEEL = (0.66, 0.68, 0.72)
DARK = (0.22, 0.22, 0.25)
SILVER = (0.85, 0.86, 0.9)
LEATHER = (0.24, 0.15, 0.1)
WOOD = (0.36, 0.23, 0.13)
GOLD = (0.78, 0.6, 0.24)
RUST = (0.45, 0.3, 0.22)
BLOOD = (0.42, 0.05, 0.05)
MOON = (0.62, 0.78, 0.95)

FORMS = ["cleaver", "cleaver_ext", "sword", "greatsword", "cane", "whip", "axe", "poleaxe", "pistol"]


def _material():
    m = bpy.data.materials.get("WeaponMat")
    if m:
        return m
    m = bpy.data.materials.new("WeaponMat")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    ca = nt.nodes.new("ShaderNodeVertexColor")
    ca.layer_name = "Col"
    nt.links.new(ca.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.4
    bsdf.inputs["Metallic"].default_value = 0.5
    return m


class Builder:
    """Collects coloured primitives into one bmesh."""

    def __init__(self):
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.color.new("Col")

    def _add(self, tmp, color):
        tmp_me = bpy.data.meshes.new("tmp")
        tmp.to_mesh(tmp_me)
        tmp.free()
        start = len(self.bm.faces)
        self.bm.from_mesh(tmp_me)
        bpy.data.meshes.remove(tmp_me)
        self.bm.faces.ensure_lookup_table()
        for f in self.bm.faces[start:]:
            shade = 0.85 + 0.15 * max(-1.0, min(1.0, f.normal.z))
            for loop in f.loops:
                loop[self.col] = (color[0] * shade, color[1] * shade, color[2] * shade, 1.0)

    def box(self, center, size, color, taper_top=1.0):
        t = bmesh.new()
        bmesh.ops.create_cube(t, size=1.0)
        for v in t.verts:
            k = taper_top if v.co.z > 0 else 1.0
            v.co = Vector((v.co.x * size[0] * k, v.co.y * size[1] * k, v.co.z * size[2]))
        bmesh.ops.translate(t, verts=t.verts[:], vec=Vector(center))
        self._add(t, color)

    def rod(self, z0, z1, r, color, sides=8, taper=1.0, y=0.0):
        t = bmesh.new()
        bmesh.ops.create_cone(t, cap_ends=True, segments=sides, radius1=r, radius2=r * taper, depth=z1 - z0)
        bmesh.ops.translate(t, verts=t.verts[:], vec=Vector((0, y, (z0 + z1) / 2)))
        self._add(t, color)

    def ball(self, center, r, color):
        t = bmesh.new()
        bmesh.ops.create_icosphere(t, subdivisions=1, radius=r)
        bmesh.ops.translate(t, verts=t.verts[:], vec=Vector(center))
        self._add(t, color)

    def pin(self, center, r, length, color, sides=8):
        """A short cylinder across the blade (along X): a hinge pin or rivet."""
        t = bmesh.new()
        bmesh.ops.create_cone(t, cap_ends=True, segments=sides, radius1=r, radius2=r, depth=length)
        bmesh.ops.rotate(t, verts=t.verts[:], cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, "Y"))
        bmesh.ops.translate(t, verts=t.verts[:], vec=Vector(center))
        self._add(t, color)

    def wraps(self, z0, z1, r, color, n=4):
        """Grip wrapping: raised rings up a handle."""
        for i in range(n):
            z = z0 + (z1 - z0) * (i + 0.5) / n
            self.rod(z - 0.008, z + 0.008, r * 1.18, color, sides=6)

    def blade(self, z0, z1, width, thick, color, y=0.0, point=True):
        """A flat blade from z0 to z1, optionally tapering to a point."""
        self.box((0, y, (z0 + z1) / 2), (thick, width, z1 - z0), color, taper_top=0.25 if point else 1.0)

    def teeth(self, z0, z1, y, n, color):
        step = (z1 - z0) / n
        for i in range(n):
            self.box((0, y, z0 + step * (i + 0.5)), (0.012, 0.03, step * 0.6), color, taper_top=0.3)

    def finish(self, name, collection):
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        for p in me.polygons:
            p.use_smooth = False
        me.materials.append(_material())
        ob = bpy.data.objects.new(name, me)
        collection.objects.link(ob)
        return ob


def build(name, collection):
    b = Builder()
    if name == "cleaver":
        # folded saw cleaver: short heavy blade, saw teeth on the back, the hinge at its heel
        b.rod(-0.13, 0.07, 0.02, LEATHER, sides=6)
        b.wraps(-0.11, 0.05, 0.02, DARK)
        b.box((0, 0, 0.09), (0.03, 0.08, 0.04), DARK)
        b.pin((0, 0.0, 0.1), 0.026, 0.05, STEEL)
        b.blade(0.1, 0.66, 0.12, 0.02, STEEL, y=0.02, point=False)
        b.box((0, 0.045, 0.38), (0.024, 0.02, 0.5), SILVER)              # the honed edge
        b.box((0, 0.0, 0.4), (0.022, 0.018, 0.44), DARK)                 # a fuller
        b.box((0, 0.03, 0.5), (0.023, 0.05, 0.12), BLOOD)                # old blood
        b.box((0, 0.02, 0.67), (0.02, 0.12, 0.03), RUST)
        b.teeth(0.14, 0.64, -0.05, 9, RUST)
        b.ball((0, 0, -0.15), 0.024, DARK)
    elif name == "cleaver_ext":
        # extended: the handle opens into a long shaft with the saw at the end
        b.rod(-0.13, 0.62, 0.021, LEATHER, sides=6)
        b.wraps(-0.11, 0.08, 0.021, DARK)
        b.wraps(0.3, 0.5, 0.021, DARK, n=3)
        b.box((0, 0, 0.64), (0.035, 0.07, 0.05), DARK)
        b.pin((0, 0.0, 0.65), 0.03, 0.06, STEEL)
        b.box((0, 0.03, 0.6), (0.03, 0.03, 0.12), DARK)                  # hinge plates
        b.blade(0.66, 1.5, 0.12, 0.02, STEEL, y=0.02, point=False)
        b.box((0, 0.045, 1.08), (0.024, 0.02, 0.8), SILVER)
        b.box((0, 0.0, 1.08), (0.022, 0.018, 0.7), DARK)
        b.teeth(0.7, 1.46, -0.05, 13, RUST)
        b.box((0, 0.02, 1.0), (0.021, 0.1, 0.12), BLOOD)
        b.box((0, 0.02, 1.3), (0.021, 0.08, 0.08), BLOOD)
        b.ball((0, 0, -0.15), 0.024, DARK)
    elif name == "sword":
        # holy longsword: a fullered blade, a quillon crossguard with curled ends, a pale pommel stone
        b.rod(-0.14, 0.08, 0.018, LEATHER, sides=6)
        b.wraps(-0.12, 0.06, 0.018, GOLD, n=3)
        b.ball((0, 0, -0.16), 0.026, GOLD)
        b.ball((0, 0, -0.185), 0.014, MOON)
        b.box((0, 0, 0.09), (0.035, 0.24, 0.035), GOLD)
        b.ball((0, 0.125, 0.105), 0.02, GOLD)
        b.ball((0, -0.125, 0.105), 0.02, GOLD)
        b.box((0, 0, 0.14), (0.02, 0.07, 0.06), GOLD, taper_top=0.6)    # the ricasso's langet
        b.blade(0.1, 1.02, 0.055, 0.012, SILVER)
        b.box((0, 0, 0.5), (0.014, 0.012, 0.7), STEEL)                   # the fuller
    elif name == "greatsword":
        # the longsword slotted into its heavy sheath, with a crescent moon on its face
        b.rod(-0.16, 0.08, 0.02, LEATHER, sides=6)
        b.wraps(-0.14, 0.06, 0.02, GOLD, n=3)
        b.ball((0, 0, -0.18), 0.028, GOLD)
        b.ball((0, 0, -0.205), 0.015, MOON)
        b.box((0, 0, 0.09), (0.04, 0.26, 0.04), GOLD)
        b.blade(0.1, 1.78, 0.2, 0.05, DARK, point=False)
        b.box((0, 0, 1.79), (0.05, 0.2, 0.04), GOLD, taper_top=0.4)
        b.box((0, 0.101, 0.94), (0.052, 0.012, 1.68), GOLD)
        b.box((0, -0.101, 0.94), (0.052, 0.012, 1.68), GOLD)
        b.box((0, 0, 0.5), (0.055, 0.06, 0.5), SILVER)
        for k in range(5):                                               # a crescent of studs
            a = math.radians(-70 + 35 * k)
            b.ball((0.028, math.sin(a) * 0.06, 1.25 + math.cos(a) * 0.06), 0.014, MOON)
        b.box((0.026, 0, 1.55), (0.01, 0.16, 0.012), GOLD)
    elif name == "cane":
        # the blades are hidden segments: silver rings mark the joints
        b.rod(-0.1, 0.92, 0.016, DARK, sides=6)
        for z in (0.2, 0.36, 0.52, 0.68, 0.84):
            b.rod(z - 0.006, z + 0.006, 0.02, SILVER, sides=6)
        b.wraps(-0.08, 0.06, 0.016, LEATHER, n=3)
        b.ball((0, 0, -0.12), 0.032, SILVER)
        b.box((0, 0, 0.08), (0.03, 0.03, 0.02), SILVER)
        b.rod(0.88, 0.96, 0.018, SILVER, sides=6, taper=0.4)
    elif name == "whip":
        # just the handle: the blades on their cord are simulated in the game (whip_rope.gd)
        b.rod(-0.1, 0.24, 0.017, DARK, sides=6)
        b.wraps(-0.08, 0.18, 0.017, LEATHER, n=4)
        b.ball((0, 0, -0.12), 0.032, SILVER)
        b.box((0, 0, 0.25), (0.03, 0.03, 0.03), SILVER)
    elif name == "axe":
        b.rod(-0.16, 0.55, 0.022, WOOD, sides=6)
        b.wraps(-0.14, 0.06, 0.022, LEATHER, n=4)
        b.box((0, 0.11, 0.45), (0.02, 0.2, 0.17), STEEL, taper_top=1.15)
        b.box((0, 0.17, 0.38), (0.021, 0.08, 0.06), STEEL)               # the bearded lower edge
        b.box((0, 0.2, 0.45), (0.022, 0.03, 0.24), SILVER)
        b.box((0, -0.06, 0.46), (0.02, 0.1, 0.05), DARK, taper_top=0.4)
        b.box((0, 0, 0.57), (0.03, 0.03, 0.04), DARK)
        b.box((0, 0, 0.36), (0.028, 0.03, 0.16), DARK)                   # langet down the haft
        for z in (0.42, 0.48):
            b.pin((0, 0.06, z), 0.01, 0.03, SILVER)                      # rivets
    elif name == "pistol":
        # flintlock for the left hand: the barrel runs along the hand bone (+Z here), so it
        # points where the arm points; -Y here is "up" when the arm is raised to aim
        b.rod(0.0, 0.34, 0.017, DARK, sides=8, y=-0.04)
        b.rod(0.31, 0.35, 0.022, GOLD, sides=8, y=-0.04)
        b.rod(0.12, 0.14, 0.021, GOLD, sides=8, y=-0.04)
        b.box((0, -0.03, 0.07), (0.045, 0.05, 0.16), DARK)
        b.box((0, -0.065, 0.02), (0.012, 0.03, 0.04), STEEL)
        b.box((0, -0.07, 0.07), (0.012, 0.02, 0.03), STEEL)              # the hammer
        b.box((0, 0.0, 0.0), (0.03, 0.03, 0.05), STEEL)                  # trigger guard
        b.box((0, 0.035, -0.005), (0.04, 0.12, 0.05), WOOD)
        b.box((0, 0.09, -0.02), (0.045, 0.03, 0.06), GOLD)
    elif name == "poleaxe":
        # the haft telescopes out; held two-handed with the left hand low
        b.rod(-0.62, 1.42, 0.022, WOOD, sides=6)
        b.wraps(-0.5, -0.2, 0.022, LEATHER, n=4)
        b.wraps(0.0, 0.25, 0.022, LEATHER, n=3)
        b.rod(0.6, 0.64, 0.027, DARK, sides=6)                           # the telescope's collar
        b.rod(-0.66, -0.6, 0.026, DARK, sides=6, taper=0.3)
        b.box((0, 0.15, 1.28), (0.022, 0.28, 0.24), STEEL, taper_top=1.15)
        b.box((0, 0.24, 1.2), (0.023, 0.1, 0.08), STEEL)
        b.box((0, 0.28, 1.28), (0.024, 0.03, 0.32), SILVER)
        b.box((0, -0.09, 1.3), (0.02, 0.14, 0.06), DARK, taper_top=0.4)
        b.box((0, 0, 1.46), (0.03, 0.03, 0.1), DARK, taper_top=0.3)
        b.box((0, 0, 1.12), (0.029, 0.03, 0.22), DARK)                   # langets
        for z in (1.22, 1.3, 1.38):
            b.pin((0, 0.08, z), 0.011, 0.03, SILVER)
        b.box((0, 0, 0.0), (0.03, 0.03, 0.08), DARK)
    else:
        raise ValueError(name)
    return b.finish(name, collection)


if __name__ == "__main__" and "--" in sys.argv:
    out = sys.argv[sys.argv.index("--") + 1]
    os.makedirs(out, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    col = bpy.context.scene.collection
    obs = [build(n, col) for n in FORMS]
    bpy.ops.object.select_all(action="DESELECT")
    for ob in obs:
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(out, "weapons.glb"), export_format="GLB",
                              use_selection=True, export_yup=True)
    print("WEAPONS", [(o.name, len(o.data.polygons)) for o in obs])
