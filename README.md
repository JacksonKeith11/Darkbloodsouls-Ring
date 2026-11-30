# Soulslike Prototype

A Godot 4.7 boss-fight prototype: a knight against the Mossbound Colossus, a stone golem.
It has the core soulslike loop: rolling and backstepping with invincibility frames, lock-on, stamina,
a light combo and a chargeable heavy attack, shield blocking with guard breaks, a healing flask, and a
poise meter that drops the boss to one knee so you can land a critical hit.

![Screenshots](docs/screenshots.png)

## Running it

Open `project.godot` in Godot 4.7 (or newer 4.x) and press F5. To make a standalone build, use
Project → Export (install the export templates when Godot asks).

## Controls

| | Keyboard + mouse | Gamepad |
|---|---|---|
| Move | WASD | Left stick |
| Camera | Mouse | Right stick |
| Roll / sprint | Space: tap to roll, hold to sprint. With no direction held, a tap backsteps | B, the same way |
| Light attack | Left click | RB |
| Heavy attack | Shift + left click (hold to charge) | RT (hold to charge) |
| Block | Hold right click | Hold LB |
| Drink from flask | R | X |
| Lock on | Middle click or Q | R3 |
| Show hitboxes | F1 | Back |
| Free the mouse | Esc | |

## How it plays

- **Roll:** a snappy roll (0.56 s). You're invincible from 0.03 s to 0.33 s. The roll's recovery can be
  cancelled into another roll or an attack from 0.44 s. It costs 16 stamina. Rolls trigger when you release
  the button, so the same button can sprint while held.
- **Backstep:** tapping roll with no direction held hops 1.8 m back. You're invincible until 0.2 s. It costs 10 stamina.
- **Input buffer:** a roll, attack or drink pressed up to 0.3 s early still comes out.
- **Stamina:** 100. It refills at 50 per second after a 0.6 s pause, or a longer one if you run it dry, and
  at about a third of that rate while blocking. With an empty bar you can't roll or attack.
- **Light combo:** two hits (38 and 46 damage, 14 stamina each). Press again after the first swing to chain the second.
  You can roll out of an attack shortly after the blade has passed.
- **Heavy attack:** 85 damage, 26 stamina. Hold the button to keep the sword raised at the top of the swing.
  A full 0.6 s charge adds 50% damage and poise damage.
- **Block:** hold to raise the shield (it's up after 0.1 s). Hits from the front, within 80° either side, deal 10%
  damage and cost 1.5 stamina per point of damage. If a hit costs more stamina than you have, your guard
  breaks: half the damage lands and you're staggered for 1 s. You move slowly while blocking.
- **Flask:** 4 charges, 45 HP each. The drink takes 1.1 s and the heal lands at 0.53 s. You can only shuffle while drinking.
- **Lock-on:** picks the target nearest the centre of the screen. The camera frames you in front with the boss beyond,
  and you strafe. Pressing lock-on with nothing to target recentres the camera behind you.
- **Getting hit:** staggers you. The slam's fists knock you down, and you can't be hit while you're on the ground.
  Each attack lands at most once, even when two of its hitboxes overlap you.

### The Colossus (1300 HP)

| Attack | Range | Tells | Live frames (30 fps) | Damage |
|---|---|---|---|---|
| Slam | up to 5.2 m | Long overhead windup. It stops turning at frame 30 | Fists 44–50, shockwave 46–50 | 42 (knockdown) / 24 |
| Sweep | up to 4.2 m | Torso coils to its right. It stops turning at frame 26 | Right hand and forearm 33–44 | 34 |

After the slam it stays bent over for about 0.7 s, which is the window to punish it. It doesn't flinch
from single hits, but it has a hidden **poise** meter of 120. Each hit takes the attack's poise damage
(lights 12 and 16, heavy 40, up to 60 charged). The meter refills after 5 s without being hit. When it
empties, the golem drops to one knee for about 4 s. Walk up to its front and press light attack between
frames 16 and 100 of the kneel to drive your sword into its core: a 280-damage **critical hit**, one per
stagger. The head takes 1.25× damage.

## Tuning

Almost everything is an exported variable. Select the Player or Golem node in `scenes/main.tscn` and
change values in the Inspector: roll and backstep timings, i-frames, stamina costs, block numbers, flask
charges, poise, critical damage and speeds. The player's attacks are in the `attacks` table in
`scripts/player.gd`. The golem's attacks, frame windows, hitbox sizes and damage are in the `attacks`,
`hitbox_defs` and `hurtbox_defs` tables at the top of `scripts/golem.gd`.

The knight's animations follow the state machine. Each move maps its timings onto its animation, so
changing a timing in the Inspector stretches the animation to match.

Press F1 in game to see hurtboxes (blue) and live hitboxes (red).

## Layout

```
scenes/main.tscn        arena, lighting, player, golem, camera, HUD
scenes/player.tscn      the knight: model, body collider, hurtbox
scenes/golem.tscn       the golem model and its body collider
scripts/player.gd       movement, roll/backstep/sprint, stamina, attacks, block, flask, critical, lock-on, hit reactions
scripts/golem.gd        AI, attacks, poise and stagger, bone-attached hit/hurtboxes, death
scripts/hitbox.gd       damaging volume: on for active frames, one hit per target, checks in-between positions on fast swings
scripts/hurtbox.gd      hittable volume that forwards hits to its owner's take_hit()
scripts/camera_rig.gd   orbit and lock-on camera with a spring arm
scripts/hud.gd          bars, flask count, boss bar, reticle, YOU DIED / GREAT ENEMY FELLED
scripts/inputs.gd       every input binding, registered in code
scripts/game.gd         hit-stop, camera shake, debug-box toggle (autoload)
scripts/model_util.gd   switches on the vertex colours the Blender models use
assets/knight/          knight.glb and the Blender script that builds, rigs and animates it
assets/golem/           golem.glb and its Blender script (plus render.py for previews)
tests/                  headless combat test and a screenshot script
```

Physics layers: 1 world, 2 player body, 3 enemy body, 4 player hurtbox, 5 enemy hurtbox.

## Checks

```
godot --headless --fixed-fps 60 res://tests/combat_test.tscn
```

The test runs 35 checks: rolls (well-timed, too early), the backstep, blocking and guard breaks, the
flask, the light combo, heavy and charged heavy damage, stamina rules, breaking the golem's poise and the
critical hit, lock-on, one hit per attack, and death. The exit code is the number of failures.
After adding a script with a new `class_name`, run `godot --headless --import` once first.

`res://tests/shots.tscn -- <folder>` renders eight screenshots. It needs a display, not `--headless`.

## Rebuilding the models

Both characters are generated entirely in Blender. The scripts cover the meshes, the rig and every animation:

```
blender -b -P assets/knight/source/build_knight.py -- /tmp/knight && cp /tmp/knight/knight.glb assets/knight/
blender -b -P assets/golem/source/build_golem.py -- /tmp/golem && cp /tmp/golem/golem.glb assets/golem/
```

To preview frames, run `ARM=KnightRig CAMSCALE=0.42 blender -b /tmp/knight/knight.blend -P assets/golem/source/render.py -- out side Roll:4,7`.
If you change an animation's timing, update the matching marks in `player.gd` (`anim_marks` and the `_sync`
calls) or the frame windows in `golem.gd`.

## Not done yet

- No strafe or walk-back animations: while locked on, the knight plays its run cycle in whatever direction it moves.
- No sound, menus or checkpoint.
- The golem has two attacks.
