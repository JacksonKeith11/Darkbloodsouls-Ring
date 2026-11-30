# Hitboxes, hurtboxes and physics layers

`scripts/hitbox.gd` (class `Hitbox`), `scripts/hurtbox.gd` (class `Hurtbox`), `scripts/projectile.gd`
(class `Projectile`, a moving `Hitbox`) and `scripts/debug_shapes.gd` (F1 overlay).

## Physics layers

| Layer | Bit | Used by |
|---|---|---|
| 1 world | 1 | floor, invisible boundary wall |
| 2 player_body | 2 | the knight's CharacterBody3D (mask: world, enemy body) |
| 3 enemy_body | 4 | the golem's and the Hunter's CharacterBody3D (mask: world, player body) |
| 4 player_hurtbox | 8 | the knight's Hurtbox; the golem's hitboxes and the Hunter's weapon, wave and gun mask this |
| 5 enemy_hurtbox | 16 | the golem's and the Hunter's hurtboxes; the player's weapon, wave and gun ray mask this |

## How it works

- **A `Hitbox` deals damage while `active`.**
  - Each physics frame it collects overlapping areas. It also tests the positions in between with
    shape queries when it moved more than half its smallest size since the last frame.
  - It calls `Hurtbox.receive(self)` once per target per activation.
  - If the target accepts, it records the target and emits `landed(hurtbox)`.
- **Tokens:** `token` makes several hitboxes one attack. The target remembers the last token that hit
  it and refuses the same token again. Set a fresh token on every hitbox at the start of each attack.
  `rearm()` gives a multi-hit skill a new token and clears the already-hit list.
- **A `Hurtbox`** finds its target, the nearest ancestor with `take_hit(hitbox, hurtbox)`, and forwards hits
  to it. The target returns false to refuse a hit: i-frames, the same token, or dead.
  `damage_multiplier` makes a weak spot (the golem's head is 1.25).
- **`refresh_shape()`** re-reads the shapes after one is resized at runtime. It recomputes the sweep step
  and rebuilds the debug mesh. `_ready()` calls it once.
- **Projectile:** call `setup(dir, speed, reach)` before adding it to the tree. It moves itself, hits each
  target once and frees itself at `max_range`.

## Directives

- Keep every damaging volume on `Hitbox`, never on a raw `Area3D`, so it gets the swept checks, tokens
  and debug view.
- Damage, stagger (0 none, 1 stagger, 2 knockdown), knockback and `poise_damage` live on the hitbox.
  The receiver decides what they do.

## Gotchas

- **Shape size at `_ready`:** a `Hitbox` reads its shapes in `_ready`. A shape added later, or resized
  later, needs `refresh_shape()`.
- **Swept checks:** they step at most 16 times per frame, so a very fast, very thin hitbox can still
  tunnel. Give it some width.
- **Debug meshes** are children of the area and built from `CollisionShape3D` children. Don't add other
  `MeshInstance3D`s to a hitbox expecting them to stay: `refresh_shape()` replaces only its own.
