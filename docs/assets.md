# Models and animation (Blender pipeline)

Every model is built by a headless Blender 4.2 script; there are no hand-made assets. Change the script,
regenerate, and commit the `.glb` with the script change.

| Script | Output | Contents |
|---|---|---|
| `assets/knight/source/build_knight.py` | `assets/knight/knight.glb` | rig, armour, flask; actions Idle, Run, Roll, Backstep, Light1, Light2, Heavy, Drink, Hit, Knockdown, Death, Critical, TwoH_Idle/Run/Slash/Sweep/Heavy, Spin, Lash, Thrust, Transform, Shoot, plus StrafeL/R and QuickstepL/R/B (and TwoH_ versions) from the `strafe()` and `quickstep()` helpers |
| `assets/golem/source/build_golem.py` | `assets/golem/golem.glb` | rocks rigidly bound to bones, glowing joint orbs, actions Idle, Walk, Slam, Sweep, SweepBack, Stagger, Stomp, Charge, Burst, Roar |
| `assets/weapons/source/build_weapons.py` | `assets/weapons/weapons.glb` | both forms of every trick weapon plus the pistol, in grip space |
| `assets/arena/source/build_arena.py` | `assets/arena/arena.glb` | the arena pieces (see [arena.md](arena.md)) |
| `assets/golem/source/render.py` | PNGs | Cycles renders of a rig's actions for checking poses |

The regenerate commands are in CLAUDE.md.

## Conventions

- **Axes:** characters face −Y in Blender, with Z up and +X on their left. glTF export turns this into
  Godot's −Z forward / Y up, and the scenes rotate the model 180° so it faces the node's forward.
- **Rigid skinning:** every mesh part is weighted 1.0 to one bone, with no weight painting. Gaps at
  joints are hidden by orbs (golem) or overlapping armour (knight).
- **Vertex colours:** all colours are vertex colours. Godot's glTF import ignores them, so
  `ModelUtil.use_vertex_colours()` must be called on every instanced model, or it renders white.
- **Poses** are rotations in *armature* axes relative to the parent's posed frame.
  - +X pitches upward bones forward, but swings hanging limbs backward. Torso pitch therefore swings
    the arms too: compensate in the arm.
  - `"world_rot"` sets a bone's final orientation directly.
  - `"_ik_left": offset` puts the left hand on the weapon's grip, a two-bone IK solve for two-handed
    poses.
- **Timing:** actions are authored at 30 fps. Gameplay timings live in code, and the game stretches
  animations to fit (see `ANIM_MARKS` in [weapons.md](weapons.md) and the frame windows in
  [golem.md](golem.md)).
- **Weapons** are modelled along +Z with the grip at the origin, and hung on the knight's `sword` bone,
  whose +Y runs along the weapon.

## Checking poses

Add `PREVIEW_WEAPON=<form>` to the knight build to save a `.blend` with that weapon in hand, then run
`ARM=KnightRig CAMSCALE=0.5 blender -b /tmp/knight/knight.blend -P assets/golem/source/render.py -- OUT three Spin:12 Light1:6,10`
(views: front, side or three). Look at the renders after every pose change; first attempts at poses
are often wrong. Eevee needs a GPU, so `render.py` uses Cycles on the CPU.

## Gotchas

- **Reimport:** after replacing a `.glb`, run `godot --headless --import`, or the game keeps the old
  import.
- **Changing an action's keyframes** shifts the windows in `ANIM_MARKS` and the golem's `attacks` frames.
  Update them in the same change.
- **Glow material:** the golem's glow is found by looking for emissive materials (`_find_glow()`). A
  remodel must keep one emissive material for the core, eyes and orbs.
