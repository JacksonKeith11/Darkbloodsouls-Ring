# Trick weapons, skills and the gun

`scripts/weapon_data.gd` (class `WeaponData`, all data), the weapon parts of `scripts/player.gd`,
`scripts/projectile.gd`, `scripts/whip_rope.gd`, `scripts/weapon_trail.gd`, and the models in
`assets/weapons/weapons.glb` (built by `assets/weapons/source/build_weapons.py`). The README has
the movesets and the skills table.

## How it works

- **Weapons and forms.**
  - `WeaponData.WEAPONS` lists the four weapons, each with two forms. `ORDER` is the loadout order.
  - `FORMS` holds each form's mesh name, `two_handed`, hitbox `[centre, length, width]` (metres along
    the grip bone), rally multiplier, light combo, chargeable heavy and transform attack.
- **Moves** come from `move(anim, windup, active, recovery, damage, poise, lunge, cost, charge)`.
  - `_start_attack()` sets the hitbox's damage, poise and a fresh `token`, then soft-locks.
  - `_state_attack()` runs windup → live frames → recovery. It holds a heavy at the top while the
    button is down (up to +50% damage) and allows combo, transform-attack or roll presses once the
    live frames end.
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

## Adding a weapon or form

1. Model the form in `build_weapons.py` in grip space (along +Z) and regenerate `weapons.glb`.
2. Add the form to `FORMS` and a skill to `SKILLS`, and the weapon to `WEAPONS` and `ORDER`.
3. Any new animation needs an action in `build_knight.py` and an entry in `ANIM_MARKS`.
4. Add a check to `tests/combat_test.gd`. The skill-cost loop already covers every form in `ORDER`.

## Gotchas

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
