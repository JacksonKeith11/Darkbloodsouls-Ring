# Soulslike Prototype

A Godot 4.7 boss-fight prototype: a knight against the Mossbound Colossus, a stone golem.
It has trick weapons with two forms each in the style of Bloodborne, and rally: hit back quickly to
win back health you just lost. It also has rolling and backstepping with invincibility frames, lock-on,
stamina, chargeable heavy attacks, a healing flask, and a poise meter that drops the boss to one knee
so you can land a critical hit.

![Screenshots](docs/screenshots.png)

## Running it

Open `project.godot` in Godot 4.7 (or newer 4.x) and press F5. Pick a weapon, then fight. To make a
standalone build, use Project → Export (install the export templates when Godot asks).

## Controls

| | Keyboard + mouse | Gamepad |
|---|---|---|
| Move | WASD | Left stick |
| Camera | Mouse | Right stick |
| Roll / sprint | Space: tap to roll, hold to sprint. With no direction held, a tap backsteps | B, the same way |
| Light attack | Left click | RB |
| Heavy attack | Shift + left click (hold to charge) | RT (hold to charge) |
| Transform weapon | Right click or F (mid-combo: transform attack) | LB |
| Drink from flask | R | X |
| Lock on | Middle click or Q | R3 |
| Show hitboxes | F1 | Back |
| Free the mouse | Esc | |

On the loadout screen, pick with W/S, the arrows, the D-pad or keys 1–4, and confirm with Enter, Space, a
click or A. Retrying brings it back with your last pick selected.

## Trick weapons

Each weapon has a normal form and a trick form. Transforming from a standstill takes 0.5 s, and you can
still walk. Pressing transform during a combo, after the swing has landed, switches form *and* attacks
in one motion: the **transform attack**, which hits harder than either form's normal light. There's no
shield, so your defence is dodging and rally.

| Weapon | Normal form | Trick form |
|---|---|---|
| Saw Cleaver | Fast short slashes (32–34), light cost. Best rally (×1.3) | Two-handed extended saw: sweeps and slashes (46–50) with 1.5 m reach. Heavy 98 |
| Holy Moonsword | Thrusts and slashes (38–42), long lunge. Heavy 80 | Sheathed greatsword: slow two-handed swings (62–66), heavy 125. Breaks poise fastest |
| Threaded Cane | Very fast thrusts and swipes (28–30) for 10 stamina. Low poise damage | Whip: wide lashes that reach about 3 m. The heavy is a full spin |
| Hunter Axe | Heavy-hitting chops (42–46). Heavy 86 | Two-handed poleaxe: wide sweeps (56–58) and a spinning heavy (100) |

Every heavy can be charged for up to +50% damage and poise damage by holding the button.
All the numbers are in `scripts/weapon_data.gd`.

## Rally

When you take a hit, the health you lost stays on the bar in **orange**. It stays fully recoverable for
1 s, then drains away at 12 HP per second. Every hit you land wins some of it back: 40% of the damage
you deal, times the weapon form's rally multiplier. A critical hit counts with its full 280 damage.
Taking another hit replaces whatever orange was left with the new loss.

## How it plays

- **Roll:** a snappy roll (0.56 s). You're invincible from 0.03 s to 0.33 s. The roll's recovery can be
  cancelled into another roll or an attack from 0.44 s. It costs 16 stamina. Rolls trigger when you release
  the button, so the same button can sprint while held.
- **Backstep:** tapping roll with no direction held hops 1.8 m back. You're invincible until 0.2 s. It costs 10 stamina.
- **Input buffer:** a roll, attack, transform or drink pressed up to 0.3 s early still comes out.
- **Stamina:** 100. It refills at 50 per second after a 0.6 s pause, or a longer one if you run it dry. With an
  empty bar you can't roll or attack.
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
from single hits, but it has a hidden **poise** meter of 120, and each hit takes the move's poise damage.
The meter refills after 5 s without being hit. When it empties, the golem drops to one knee for about 4 s.
Walk up to its front and press light attack between frames 16 and 100 of the kneel to drive your weapon
into its core: a 280-damage **critical hit**, one per stagger. The head takes 1.25× damage.

## Tuning

Almost everything is an exported variable. Select the Player or Golem node in `scenes/main.tscn` and
change values in the Inspector: roll and backstep timings, i-frames, stamina costs, rally hold, drain and
ratio, transform timing, flask charges, poise, critical damage and speeds. Every weapon form's moves
(timings, damage, poise damage, lunge, stamina, charge), reach, hitbox size and rally multiplier live in
`scripts/weapon_data.gd`. The golem's attacks, frame windows, hitbox sizes and damage are in the tables at
the top of `scripts/golem.gd`.

The knight's animations follow the state machine. Each move maps its timings onto its animation (marks in
`WeaponData.ANIM_MARKS`), so the same animation can play faster for the cane and slower for the greatsword.

Press F1 in game to see hurtboxes (blue) and live hitboxes (red).

## Layout

```
scenes/main.tscn        arena, lighting, player, golem, camera, HUD
scenes/player.tscn      the knight: model, body collider, hurtbox
scenes/golem.tscn       the golem model and its body collider
scripts/player.gd       movement, roll/backstep/sprint, stamina, weapons and transforms, rally, flask, critical, lock-on, hit reactions
scripts/weapon_data.gd  the four trick weapons: both forms' movesets, reach, hitboxes, rally
scripts/golem.gd        AI, attacks, poise and stagger, bone-attached hit/hurtboxes, death
scripts/hitbox.gd       damaging volume: on for active frames, one hit per target, checks in-between positions on fast swings
scripts/hurtbox.gd      hittable volume that forwards hits to its owner's take_hit()
scripts/camera_rig.gd   orbit and lock-on camera with a spring arm
scripts/hud.gd          bars (rally in orange), flasks, weapon, boss bar, reticle, banners, the loadout screen
scripts/main.gd         builds the arena ring, runs the loadout-then-fight flow and retries
scripts/inputs.gd       every input binding, registered in code
scripts/game.gd         hit-stop, camera shake, debug-box toggle, the chosen weapon (autoload)
scripts/model_util.gd   switches on the vertex colours the Blender models use
assets/knight/          knight.glb and the Blender script that builds, rigs and animates it
assets/weapons/         weapons.glb (all eight forms) and its Blender script
assets/golem/           golem.glb and its Blender script (plus render.py for previews)
tests/                  headless combat test and a screenshot script
```

Physics layers: 1 world, 2 player body, 3 enemy body, 4 player hurtbox, 5 enemy hurtbox.

## Checks

```
godot --headless --fixed-fps 60 res://tests/combat_test.tscn
```

The test runs 46 checks:
- **Dodging:** well-timed and early rolls, the backstep.
- **Weapons:** every weapon form's light attack landing, transforming both ways (the form, the model, the two-handed stance),
  transform attacks, the whip out-reaching the cane, heavy and charged heavy damage.
- **Rally:** gaining it, winning it back, draining, being replaced.
- **Everything else:** the flask, stamina rules, the golem's poise break and the critical hit, lock-on, one hit per attack,
  and death.

The exit code is the number of failures. After adding a script with a new `class_name`, run
`godot --headless --import` once first.

`res://tests/shots.tscn -- <folder>` renders the loadout screen, each weapon form mid-swing, and rally. It
needs a display, not `--headless`.

## Rebuilding the models

Everything is generated in Blender. The scripts cover the meshes, the rigs and every animation:

```
blender -b -P assets/knight/source/build_knight.py -- /tmp/knight && cp /tmp/knight/knight.glb assets/knight/
blender -b -P assets/weapons/source/build_weapons.py -- /tmp/weapons && cp /tmp/weapons/weapons.glb assets/weapons/
blender -b -P assets/golem/source/build_golem.py -- /tmp/golem && cp /tmp/golem/golem.glb assets/golem/
```

Weapons are built in grip space (grip at the origin, weapon along +Z) and hang on the knight's `sword`
bone. To see one in the knight's hand, build the knight with `PREVIEW_WEAPON=poleaxe` and render frames with
`ARM=KnightRig CAMSCALE=0.5 blender -b /tmp/knight/knight.blend -P assets/golem/source/render.py -- out three Spin:12`.
If you change an animation's timing, update its marks in `WeaponData.ANIM_MARKS` (or the `_sync` calls in
`player.gd`, or the frame windows in `golem.gd`).

## Not done yet

- No strafe or walk-back animations: while locked on, the knight plays its run cycle in whatever direction it moves.
- The whip is rigid. It doesn't curl.
- No sound, menus beyond the loadout, or checkpoint.
- The golem has two attacks.
