# Models and animation (Blender pipeline)

Every model is built by a headless Blender 4.2 script; there are no hand-made assets. Change the script,
regenerate, and commit the `.glb` with the script change.

| Script | Output | Contents |
|---|---|---|
| `assets/knight/source/build_knight.py` | `assets/knight/knight.glb` | rig, bevelled armour (layered pauldrons, couters, gauntlets with finger lames, faulds, tassets, knee cops, greaves, sabatons), a gorget and a hunter's high collar, a keeled breastplate with a trimmed tabard and a sash, blood vials on the belt, coat panels on the thighs, a helm with a bevor, cheek plates and a swept plume, the cape on three bones, flask; actions Idle, Run, Roll, Backstep, Light1, Light2, Heavy, Drink, Hit, Knockdown, Death, Critical, TwoH_Idle/Run/Slash/Sweep/Heavy, Spin, Lash, Thrust, Transform, Shoot, the moveset actions Light3, Heavy2, RollSlash, Leap, TwoH_Overhead, TwoH_Heavy2, TwoH_Rising, TwoH_Leap, TwoH_Thrust, the dual-blade Twin_Cross and Twin_Rend (and a `sword.L` off-hand grip bone), plus StrafeL/R and QuickstepL/R/B (and TwoH_ versions) from the `strafe()` and `quickstep()` helpers |
| `assets/golem/source/build_golem.py` | `assets/golem/golem.glb` | chiselled rocks rigidly bound to bones, knuckled fists, a jaw, a back ridge, glowing joint orbs, crystals and rune cracks (all one emissive material), hanging moss and vines (`strand()`); actions Idle, Walk, Slam, Sweep, SweepBack, Stagger, Stomp, Charge, Burst, Roar |
| `assets/executioner/source/build_executioner.py` | `assets/executioner/executioner.glb` | the Hollow Executioner: a cage hood with ember eyes and a ragged hood behind it, a barrel chest and gut crossed by chains, a ringed belt, a stained apron with a ragged hem, pauldrons, bandaged forearms with broken shackles, iron-capped boots, and a crescent axe on its own `axe` bone (child of `hand.R`) with an ember edge; actions Idle, Walk, Overhead, Feint, Sweep, Kick, Stagger, ChainSpin, Roar, Death |
| `assets/clockwork/source/build_clockwork.py` | `assets/clockwork/clockwork.glb` | the Clockwork Knight: brass plates, a clock dial (emissive, with the visor slit and the sword's fuller: its tell), a gear-stack waist, a vent with pipes, a great helm with a gear crest, a tower shield on a left arm whose rest pose is the guard, a long sword on its own `sword` bone; actions Idle, Walk, Thrust, Sweep, Bash, Triple, Charge, Stagger, Roar, Burst, Spin, Death |
| `assets/weapons/source/build_weapons.py` | `assets/weapons/weapons.glb` | both forms of every trick weapon, the off-hand dagger (`fangs_offhand`) and the pistol, in grip space; `curve()` builds curved blades (sickle, scythe) from overlapping segments, `bell()` the Bellbreaker's head |
| `assets/arena/source/build_arena.py` | `assets/arena/arena.glb` | the arena pieces (see [arena.md](arena.md)) |
| `assets/golem/source/render.py` | PNGs | Cycles renders of a rig's actions for checking poses (`TARGET_Z` and `LENS` frame a close-up, e.g. `TARGET_Z=3.6 LENS=130` on the knight's helm at `CAMSCALE=0.5`) |

The regenerate commands are in CLAUDE.md.

## Conventions

- **Axes:** characters face −Y in Blender, with Z up and +X on their left. glTF export turns this into
  Godot's −Z forward / Y up, and the scenes rotate the model 180° so it faces the node's forward.
- **Rigid skinning:** every mesh part is weighted 1.0 to one bone, with no weight painting. Gaps at
  joints are hidden by orbs (golem) or overlapping armour (knight). The one exception is the knight's
  cape: a single sheet whose weights blend down `cape.1`–`cape.3`, so it bends smoothly when the game's
  spring bones swing it. The actions leave those bones at rest.
- **Vertex colours:** all colours are vertex colours. Godot's glTF import ignores them, so
  `ModelUtil.use_vertex_colours()` must be called on every instanced model, or it renders white.
- **Poses** are rotations in *armature* axes relative to the parent's posed frame.
  - +X pitches upward bones forward, but swings hanging limbs backward. Torso pitch therefore swings
    the arms too: compensate in the arm.
  - `"world_rot"` sets a bone's final orientation directly.
  - `"_ik_left": offset` puts the left hand on the weapon's grip, a two-bone IK solve for two-handed
    poses.
- **Strikes** (knight): `strike()` builds an attack as rest → windup → hit → follow-through → rest. The hit
  key eases out (`QUAD`/`EASE_OUT`), so the blade carries on past the hit. `past(a, b, k)` makes the
  follow-through by extrapolating each bone's a→b move by k. Extra keys (anticipation dips, holds) go in
  `extra` and never move the windup and hit frames the game syncs to.
  - **Don't change the windup → hit segment.** It's the game's live frames, so its timing decides what the
    blade reaches. Easing into the hit leaves the blade near the windup pose for most of those frames;
    when it was tried, multi-hit skills dropped hits.
  - A follow-through key turns the hit key from an extreme into a pass-through. Blender's automatic
    handles then give it speed, which skews the segment the same way, so `strike()` flattens the hit
    key's handles.
  - A key's interpolation shapes the segment *after* it, so put easing on the key that starts the move.
- **The knight's reactions** keep the lengths the game syncs them to (Hit 14 f over `stagger_time`, Knockdown 35 f over
  `knockdown_time`, Drink 33 f healing at f16, Death 45 f held): the hit snaps the head and stumbles a step back,
  the knockdown buckles, bounces, settles and comes up through a kneel, the drink bends the knees and shakes the
  head after, the death sways on its knees and lies with the head turned aside.
- **Flinches:** the golem, the Executioner and the Clockwork Knight each have `FlinchR` and `FlinchL` (26 frames,
  built by `flinch_keys(side)`): struck from the right, the right shoulder is driven back, so the torso turns
  to its right; the first key eases out so the reel is sharp.
- **Stances:** each character's `BASE` is its ready stance, and every action starts and ends there, so it
  sets the whole character's attitude: the knight low and guarded, the golem and the Executioner hunched.
  Changing it moves bones the attack keys don't override, so run the combat test after (every move must
  still land from 2 m).
- **Jumps:** the leaps lift the hips (`air_legs`, hips +0.28 m) in the windup; the game moves the knight
  forward with the lunge, not the animation.
- **Keep gameplay frames as they were (both characters).** Polish keys go outside the live frames and
  outside the windows a player punishes.
  - A recovery key on the golem's sweep held its arm somewhere else while the knight counterattacked, and
    an edge-of-reach hit stopped landing.
  - After changing an action, run the combat test. To find out why a hit stopped landing, run the old
    `.glb` (`git show HEAD:assets/...`) against the new one in a temporary test scene.
- **Golem rocks:** `rock()` displaces a subdivided cube with noise, then slices one to three flat chisel
  cuts off it (`bisect_plane` plus `holes_fill`). Colours are per corner: darker toward each rock's
  underside, mottled by noise, and moss in patches on upward faces. `crystal()` grows a six-sided glowing
  prism; crystals share the core's emissive material, so the game's phase-two glow lights them too.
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
  remodel must keep one emissive material for the core, eyes, orbs and crystals.
- **Cycles washes out emissive parts** to white in `render.py` previews. Check the crystals' colour in
  the game's screenshots instead.
- **Hiding a part for a move:** the Executioner's `axe` bone is listed in `SCALED`, so it gets scale keys;
  ChainSpin scales it to almost nothing (frames 20–110) while the game flies a runtime copy on a chain.
  Other bones get no scale keys, so their actions can't shrink them by accident.
- **Glow on other bosses:** the Executioner's eyes and axe edge share one emissive material (Ember), which
  `_find_glow()` treats as its core, so its parry tell flares them.
- **Cape material:** it's double-sided (`use_backface_culling = False`, exported as glTF `doubleSided`),
  because the cape is one sheet.
