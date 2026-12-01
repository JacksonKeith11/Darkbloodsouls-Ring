# Trick weapons, skills and the gun

`scripts/weapon_data.gd` (class `WeaponData`, all data), the weapon parts of `scripts/player.gd`,
`scripts/projectile.gd`, `scripts/whip_rope.gd`, `scripts/weapon_trail.gd`, and the models in
`assets/weapons/weapons.glb` (built by `assets/weapons/source/build_weapons.py`). The README has
the movesets and the skills table.

## How it works

- **Weapons and forms.**
  - `WeaponData.WEAPONS` lists the seven weapons, each with two forms. `ORDER` is the loadout order.
  - `FORMS` holds each form's mesh name, `two_handed`, hitbox `[centre, length, width]` (metres along
    the grip bone), rally multiplier, light combo, chargeable heavy and transform attack.
- **Movesets** (souls-style; see the comment at the top of `weapon_data.gd`). Each form has:
  - `light`: a chain of 3–5 moves ending in a finisher (`Light3` one-handed, `TwoH_Overhead` two-handed,
    except the whip's spin). `_combo` is the next index; it wraps after the finisher.
  - `heavy`: two moves. `_start_heavy()` plays the second if a heavy is pressed during the first.
  - `transform_attack`, `roll_attack` (out of a roll or quickstep), `backstep_attack`, `sprint_attack`.
    `_start_dodge_attack()` picks them from the state the press comes in (ROLL/QUICKSTEP, BACKSTEP, or MOVE
    while sprinting faster than `sprint_attack_speed`). A heavy press while sprinting is the sprint attack too.
  - `_last_kind` remembers what the swing in progress is. A light press after a heavy, transform attack or
    dodge attack carries on from the chain's second swing (`_combo` at least 1).
  - Helpers: `armored(m)` adds `armor: 1`; `carried(m)` adds `plant: 0.8` (the lunge carries a dodge's or
    sprint's momentum instead of planting). `with_extra(m, {...})` for anything else.
- **Hyper armour** (`is_armored_against()`, checked in `take_hit()`): during a move's windup and live frames
  (and a heavy's charge), a hit with `stagger` at or below its `armor` lands (damage, rally, blood spray) but
  doesn't interrupt. Armoured: every heavy but the cane's and whip's, two-handed finishers, leaps, and all the
  greatsword's swings.
- **Steering:** `_aim_at_target()` turns each swing to the lock or soft-lock target as it starts. Not locked
  on, the stick turns it at `windup_turn_rate` (5 rad/s) until the windup ends.
- **Moves** come from `move(anim, windup, active, recovery, damage, poise, lunge, cost, charge)`.
  - `_start_attack()` sets the hitbox's damage, poise and a fresh `token`, then soft-locks.
  - `_state_attack()` runs windup → live frames → recovery. It holds a heavy at the top while the
    button is down (up to +50% damage). A roll can cancel `roll_cancel_after` (0.08 s) after the live
    frames; the next swing, heavy, skill, shot or transform attack waits until `combo_from` (40%) of the
    recovery has passed. A press for those made any time during the swing is held until then (see
    `input_buffer` in [player.md](player.md)), so mashing gives a steady rhythm rather than a blur.
- **Weight (the "Melee feel" exports on the player):**
  - **The lunge** (`_lunge_shape()`): the knight plants (`lunge_plant`, 15% speed) at the start of the
    windup, steps hardest at 80% of the windup, and stops by the end of the live frames. It covers the same
    distance as a straight fade of `lunge` over windup and live frames would, and about 85% of it before
    the blade goes live (the old fade: 89%), so reach is unchanged. Peaking right at the end of the windup
    left 72% and cost about 5 cm at the moment of the strike.
  - **Hit-stop:** a landed hit by the knight you control freezes the world briefly (`hit_stop_light`
    0.06 s, `hit_stop_heavy` 0.1 s for 80+ damage, two-handed swings and heavies, `hit_stop_multi` 0.035 s
    per hit of a multi-hit skill) and nudges the camera. Offline only: `Game.hit_stop` is off online.
  - **Timings:** lights wind up 0.17–0.38 s and recover 0.36–0.62 s. Raising a windup slows the
    animation's anticipation to match (`_sync`), which reads as weight; keep the live frames short so the
    strike itself stays sharp.
- **Transforming:** a plain transform (TRANSFORM state) swaps form at `transform_swap_at`. Pressed
  mid-combo, it swaps instantly and swings the new form's `transform_attack`.
- **One hitbox, resized.**
  - Every form's mesh hangs on the knight's `sword` bone, and only the current one is visible.
  - A single `Hitbox` box is resized by `_fit_hitbox(reach)`, which also calls
    `sword_hitbox.refresh_shape()` when the size changes. Whip Crack's `reach` stretches it.
- **Skills** (`WeaponData.SKILLS`, one per form) are moves plus extras:
  - `blood` cost.
  - `hits`: the live frames are split into this many hits, with `rearm()` between them.
  - `repeat`: replays the strike part of the animation for each hit (the flurries).
  - `projectile`: the Moonlight Wave, a `Projectile`.
  - `buff`: damage, poise and rally multipliers for `time` seconds.
  - `reach` and `no_hit`.
- **Blood** fills by `blood_per_damage` for every point of damage dealt, plus `blood_per_critical`. A
  skill pays its cost up front.
- **Dual wielding** (the split Twin Fangs): a form with `offhand` names a second mesh (`fangs_offhand`), hung
  on the knight's `sword.L` bone (the mirrored grip, a child of `hand.L`) and shown only for that form. The
  form uses the one-handed stance and animations (`Twin_Cross`, `Twin_Rend` swing both arms), and
  `gun_away()` (two-handed or dual) hides the pistol and refuses shots. The hitbox stays on the right
  blade; the off-hand one is for show.
- **The gun** (SHOOT state) is a hitscan ray from the muzzle (`_gun_attach`, on `hand.L`) toward the
  lock or soft-lock target.
  - The `_bullet` Hitbox never overlaps anything. It carries the shot's damage into
    `Hurtbox.receive()`.
  - Then `on_shot(shooter, distance)` lets the target decide whether it was parried.
  - Two-handed forms hide the pistol and can't shoot.
- **Effects:**
  - `WeaponTrail` draws a ribbon from the hitbox's two ends while it's live (not for the whip).
  - `WhipRope` is a verlet cord pulled toward the straight pose, purely visual. Call `straighten()` when
    the form changes.

## Animations for the movesets

The finishers, heavy follow-ups and movement attacks have their own actions in `build_knight.py`: `Light3`
(overhead chop), `Heavy2` (backhand sweep), `RollSlash` (rising slash from a crouch), `Leap` (airborne into a
slam), and the two-handed `TwoH_Overhead`, `TwoH_Heavy2`, `TwoH_Rising`, `TwoH_Leap` and `TwoH_Thrust`. Their
marks are in `ANIM_MARKS`. The combat test checks every move of every form has marks and lands from 2 m, and
`tests/moveset_shots.tscn` renders each new one at its live frames.

## Weapon models

`build_weapons.py` builds each form from `Builder` primitives: `box`, `rod`, `ball`, `blade`, `teeth`, `pin`
(a cylinder across the blade: hinges, rivets) and `wraps` (grip rings). The detail (wraps, fullers, hinges at
the trick joints, langets, rivets, the greatsword's moon studs) never changes a weapon's length or width, so
reach stays what the hitbox says.

## Adding a weapon or form

1. Model the form in `build_weapons.py` in grip space (along +Z) and regenerate `weapons.glb`.
2. Add the form to `FORMS` with every moveset key (`light`, `heavy`, `transform_attack`, `roll_attack`,
   `backstep_attack`, `sprint_attack`), a skill to `SKILLS`, and the weapon to `WEAPONS` and `ORDER`.
3. Any new animation needs an action in `build_knight.py` and an entry in `ANIM_MARKS`.
4. Add a check to `tests/combat_test.gd`. The skill-cost loop already covers every form in `ORDER`.

## Gotchas

- **Short weapons and the 2 m check:** the every-move check swings at the golem from 2 m. The Twin Fangs'
  dagger first missed with its slashes: a short blade needs a long lunge (3.3 m/s on its slashes) and a
  hitbox reaching about 0.68 m from the grip, like the cleaver's. Its vertical slash still fell short, so
  the dagger chains use thrusts there instead.

- **Combo timings in tests:** a combo or transform press made mid-swing now starts at the combo point,
  not two frames later. A check that presses during a swing must wait for
  `windup + active + recovery × combo_from`.
- **Edge-of-reach checks:** a check that swings at a boss still moving (an arm in its follow-through)
  depends on exactly when the blade is live, so a timing change breaks it. The rally check now resets the
  golem to idle and swings from 2 m.

- **`ANIM_MARKS`** are seconds in the animation: end of windup, end of live frames, end. If an
  animation's keyframes change in Blender, update its marks, or the strike lands visually at the wrong
  moment.
- **Hitbox centre:** the grip bone's +Y runs along the weapon, so a hitbox offset is `(0, centre, 0)`.
- **Resizing a shape:** after resizing any `Hitbox` shape at runtime, call `refresh_shape()`. The
  in-between sweep checks step by the shape's smallest size. Before that fix, the weapon kept the 1 m
  default box's step, and F1 showed a 1 m cube.
- **Buffs:** `_buff` multiplies the weapon, the wave and the gun. Apply a new multiplier everywhere
  damage is set.
- **Skill stamina:** skills still spend their move's stamina `cost`. Hunter's Rally costs 0.
