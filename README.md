# Soulslike Prototype

A Godot 4.7 boss-fight prototype: a knight against the Mossbound Colossus, a stone golem.
It has the core soulslike loop: rolling with invincibility frames, lock-on, stamina, a light combo,
and hitboxes and hurtboxes on both sides.

![Screenshots](docs/screenshots.png)

## Running it

Open `project.godot` in Godot 4.7 (or newer 4.x) and press F5. To make a standalone build, use
Project → Export (install the export templates when Godot asks).

## Controls

| | Keyboard + mouse | Gamepad |
|---|---|---|
| Move | WASD | Left stick |
| Camera | Mouse | Right stick |
| Roll / sprint | Space: tap to roll, hold to sprint | B: tap to roll, hold to sprint |
| Light attack | Left click | RB |
| Lock on | Middle click or Q | R3 |
| Show hitboxes | F1 | Back |
| Free the mouse | Esc | |

## How it plays

- **Roll:** a snappy roll (0.56 s). You're invincible from 0.03 s to 0.33 s. The roll's recovery can be
  cancelled into another roll or an attack from 0.44 s. It costs 16 stamina. With no stick input you roll the way you're facing.
- **Input buffer:** a roll or attack pressed up to 0.3 s early still comes out.
- **Stamina:** 100. Rolls cost 16, attacks 14, sprinting 14 per second. It refills at 50 per second after a
  0.6 s pause, or a longer one if you run it dry. With an empty bar you can't roll or attack.
- **Light combo:** two hits (38 and 46 damage). Press again after the first swing to chain the second. You can roll out of
  an attack shortly after the blade has passed.
- **Lock-on:** picks the target nearest the centre of the screen. The camera frames you in front with the boss beyond,
  and you strafe. Pressing lock-on with nothing to target recentres the camera behind you.
- **Getting hit:** staggers you. The slam's fists knock you down, and you can't be hit while you're on the ground.
  Each attack lands at most once, even when two of its hitboxes overlap you.

### The Colossus (1300 HP)

| Attack | Range | Tells | Live frames (30 fps) | Damage |
|---|---|---|---|---|
| Slam | up to 5.2 m | Long overhead windup. It stops turning at frame 30 | Fists 44–50, shockwave 46–50 | 42 (knockdown) / 24 |
| Sweep | up to 4.2 m | Torso coils to its right. It stops turning at frame 26 | Right hand and forearm 33–44 | 34 |

After the slam it stays bent over for about 0.7 s, which is the window to punish it. Bosses don't flinch.
The golem flashes and takes the damage. The head takes 1.25× damage.

## Tuning

Almost everything is an exported variable. Select the Player or Golem node in `scenes/main.tscn` and
change values in the Inspector: roll timings, i-frames, stamina costs, speeds and lock range. The golem's
attacks, frame windows, hitbox sizes and damage are in the `attacks`, `hitbox_defs` and `hurtbox_defs`
tables at the top of `scripts/golem.gd`. The player's combo is in `combo_steps` in `scripts/player.gd`.

Press F1 in game to see hurtboxes (blue) and live hitboxes (red).

## Layout

```
scenes/main.tscn        arena, lighting, player, golem, camera, HUD
scenes/player.tscn      the knight: body, hurtbox, sword hitbox (primitives for now)
scenes/golem.tscn       the golem model and its body collider
scripts/player.gd       movement, roll/sprint, stamina, combo, lock-on, hit reactions
scripts/golem.gd        AI, attacks, bone-attached hit/hurtboxes, death
scripts/hitbox.gd       damaging volume: on for active frames, one hit per target, checks in-between positions on fast swings
scripts/hurtbox.gd      hittable volume that forwards hits to its owner's take_hit()
scripts/camera_rig.gd   orbit and lock-on camera with a spring arm
scripts/hud.gd          bars, boss bar, reticle, YOU DIED / GREAT ENEMY FELLED
scripts/inputs.gd       every input binding, registered in code
scripts/game.gd         hit-stop, camera shake, debug-box toggle (autoload)
assets/golem/           golem.glb and the Blender script that builds, rigs and animates it
tests/                  headless combat test and a screenshot script
```

Physics layers: 1 world, 2 player body, 3 enemy body, 4 player hurtbox, 5 enemy hurtbox.

## Checks

```
godot --headless --fixed-fps 60 res://tests/combat_test.tscn
```

This checks lock-on, the slam landing on a player who stands still, a well-timed roll avoiding it, an early roll
still getting hit, the sweep, one hit per attack, the sword damaging the golem, stamina costs, the combo
chain and death. The exit code is the number of failures.

`res://tests/shots.tscn -- <folder>` renders six screenshots. It needs a display, not `--headless`.

## Rebuilding the golem

The golem is generated entirely in Blender by `assets/golem/source/build_golem.py`. That covers the rocks, the
19-bone rig and the Idle, Walk, Slam and Sweep animations:

```
blender -b -P assets/golem/source/build_golem.py -- /tmp/golem && cp /tmp/golem/golem.glb assets/golem/
```

If you change an attack's timing in Blender, update its frame windows in `golem.gd` to match.

## Not done yet

- The knight is built from primitives with procedural animation. It needs a rigged model (Mixamo works).
- No healing, heavy attack, blocking, sound or menus.
- The golem has two attacks and no stagger or poise-break.
