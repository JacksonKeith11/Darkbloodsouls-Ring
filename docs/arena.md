# The arena and lighting

`scripts/arena.gd` (the Arena node in `scenes/main.tscn`), `shaders/floor.gdshader`, the pieces in
`assets/arena/arena.glb` (built by `assets/arena/source/build_arena.py`), and the WorldEnvironment and
moonlight (the `Sun` node) in `scenes/main.tscn`.

## How it works

- **The floor:** the 64 m plane in `main.tscn` gets the shader material in `_floor()`. The shader draws:
  - flagstones laid in rings, with grout;
  - a crescent medallion at the centre;
  - bronze inlay rings at r 3.1, 12 and 21.75, with 8 spokes;
  - noise for detail and normals.

  It's all procedural: there are no textures on disk.
- **Architecture:** `arena.glb` holds separate meshes:
  - steps, column, column_broken, lintel, parapet;
  - brazier, brazier_bowl, spire, rubble.

  `_load_parts()` keeps their meshes, and `_place()` instances them with code-built materials:
  triplanar stone, dark stone, bronze and a flat silhouette.
- **The layout:**
  - The plaza (r 22.5), then three steps up to a platform at y 0.9.
  - 16 columns at r 25.4 with curved lintels. Bays 3 and 11 have fallen, leaving rubble and no lintels.
  - A parapet round the platform's edge.
  - 8 braziers between columns, each with a flickering OmniLight, flames and embers.
  - 18 spires at r 115–170 as silhouettes in the fog, and ash drifting over everything.
- **Boundary:** 48 invisible wall segments at `fight_radius` (22 m) keep the fight on the plaza.
- **Environment** (`main.tscn`):
  - AgX tonemapping, SSAO, glow and a gentle colour grade.
  - Distance and height fog, plus light volumetric fog.
  - A procedural night sky.
  - The `Sun` node is cool moonlight at −38°.

## Directives

- Clean and readable first. The plaza floor stays flat and uncluttered so attacks read clearly.
  Detail goes on the ring of architecture and beyond.
- Light the knight from the front-side as the camera usually sees it. A backlit knight turns into a
  silhouette.

## Gotchas

- **Angles are mirrored:** glTF import mirrors arc angles. An arc built from 0 to +22.5° in Blender runs
  from 0 to −22.5° in Godot, which is why lintels are rotated by `-(a + bay)`.
- **Constants:** `COLUMN_TOP` (7.27) and the radii in `arena.gd` must match `build_arena.py`. Change
  both.
- **Mixed winding:** the ring walls in `build_arena.py` are built in mixed winding.
  `bmesh.ops.recalc_face_normals` fixes them; without it, faces vanish from inside.
- **Software rendering:** it bands the sky and is slow with volumetric fog. Judge colour on a real GPU,
  and use the screenshots for layout. `volumetric_fog_density` is the first thing to lower if a machine
  struggles.
- **Screenshots:** `tests/arena_shots.tscn` renders the arena from four angles (see
  [testing.md](testing.md)).
