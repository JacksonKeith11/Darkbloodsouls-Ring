# The Fallen Hunter (second boss)

`scripts/hunter.gd` (class `Hunter`, extends `Player`), `scenes/hunter.tscn`, the boss registry
`scripts/boss_data.gd`, and the Kneel and Frenzy actions in `assets/knight/source/build_knight.py`.
The README has its numbers.

## How it works

- **It's the knight.** `Hunter` extends `Player`, so it has every state, move, animation and timing the
  player has (see [player.md](player.md) and [weapons.md](weapons.md)). The AI only presses buttons:
  - `_move_input()` returns `_ai_move`.
  - `_read_buttons()` holds a heavy's charge and sets sprinting.
  - Decisions call `request()` like the controls do.
- **The scene makes it an enemy:**
  - The body is on layer 3 (enemy body) and the hurtbox on layer 5 (enemy hurtbox).
  - `target_mask = 8`: its weapon, gun and waves hit the player's hurtbox.
  - `damage_scale = 0.55`.
  - It's in the `enemy` and `lock_target` groups.
- **Its look** is built at runtime in `_dress()`: the knight's duplicated materials tinted dark, an additive
  hit-flash overlay, and a glowing visor slit and light on a `BoneAttachment3D` on the head.
- **Targets:** like the golem, it re-picks `target` from `players` (`_pick_target`): the nearest living
  knight, favouring whoever has been hurting it, with a 2 m margin.
- **The AI** (`_think`, every `think_interval`):
  - `_steer()` turns `_mode` (approach, retreat, circle) into a direction. A requested dodge overrides it
    for 0.35 s, so the dodge goes the way it meant.
  - `_continue_combo()` presses once more per swing (`_swing_id`) while `_combo_left` lasts. The last
    press is sometimes a transform attack.
  - `_answer_swing()` reacts once per player swing (the player's hitbox token): a gun parry if the
    windup has time left, otherwise often a quickstep aside.
  - `_decide()` handles openings, drinking, stamina and the range bands. `rng` is its own
    `RandomNumberGenerator`, so tests can seed it.
- **Boss rules** replace the knight's hit reactions in `take_hit()`:
  - **Flinches:** light hits flinch it (`flinch_time`), except during heavies and skills. A third
    flinch within `flinch_window` is shrugged off, and it dodges away.
  - **Poise break:** `poise` breaks into `_break_poise()`, which plays the Kneel animation with
    `_kneeling` set. `_state_stagger()` maps its timeline (critical window until `kneel_hold`) and freezes
    during a critical hit. It has the golem's critical-hit interface: `crit_open`, `get_crit_point`,
    `begin_critical`, `receive_critical`, `end_critical`.
  - **Parry:** `on_shot()` parries during an attack's windup or a drink (`in_parry_window()`).
  - **The tell:** `_tell()` makes the visor go white-hot and its light brighter and wider while
    `in_parry_window()` is true. That matches the golem's flaring core: a glow means shoot now.
- **Phase two:** at `phase_two_at` it sets `_phase_pending`, and the next time it's free (MOVE) it plays
  the Frenzy. That's a no-hit skill whose `buff` lasts for the rest of the fight. The roar is invulnerable,
  and phase two shortens `think_interval` and raises the dodge and parry chances.
- **Flask:** it has its own flask, scaled to its health (`boss_flasks`, `boss_flask_heal`), because the
  player's 45 HP would barely touch 760.

## The boss select and spawning

- **The registry:** `BossData.ORDER` and `BOSSES` (name, blurb, scene) feed the boss select screen, with
  `MODES`, `MODE_ORDER` and `RUSH` for the mode switch and the rush card. A new boss joins the rush by being
  in `ORDER`, and needs an `apply_nightmare()` for Nightmare mode.
  `Game.boss_id` holds the pick across reloads.
- **Spawning:** the golem stands in `main.tscn`. `main.gd`'s `_spawn_boss()` swaps it for the chosen
  boss's scene before anything binds to it: same position, `target = player`, and the model turned 180°.
- **The HUD** binds through `hud.bind_boss()`. A boss needs `display_name`, `health`, `max_health`,
  `ai_enabled`, and the signals `health_changed`, `awakened`, `died` and `phase_changed`.
- **Picking a boss:** the same boss goes straight to the loadout. Another boss sets `Game.boss_id` and
  reloads the scene to the loadout.

## Adding a boss

1. Write its scene and script. It needs the HUD interface above, plus `take_hit()`, `is_alive()` and
   `get_lock_point()`. Add `crit_open()` and the other critical-hit methods if it can kneel, and
   `on_shot()` if it can be parried.
2. Add it to `BossData`. Set `hit_kind` (`&"stone"` or `&"metal"`) if weapons should chip or spark on it.
   A boss that fights like the golem can extend `Golem` instead (see [executioner.md](executioner.md)).
3. Add checks to the combat test, and a screenshot script like `tests/hunter_shots.tscn`.

## Gotchas

- **Knight-sized targets are small:** a knight's hurtbox is a 0.36 m capsule, not the golem's metre-wide
  spheres. The cleaver lands at 1.6 m and misses at 1.8; `_reach()` is the blade's far end plus about 1 m.
  Melee checks against the Hunter stand 1.5 m apart, not the golem checks' 2–3 m.
- **Facing:** knights face by turning `model.rotation.y` in world terms. A knight node must stay
  unrotated, so `_spawn_boss()` copies only the golem's position and turns the model instead.
- **Hit effects:** the player's swing chips stone and sparks on metal (`hit_kind`), and does nothing on a knight. A knight
  plays its own hurt sound and blood in `take_hit()`.
- **Leftover motion in tests:** a knight still drifting from the previous check can end up a few
  centimetres past the cleaver's 1.6 m reach, so `_hreset()` places both knights twice with a settle
  in between. That's the cause if a melee check fails only in the full run.
- **Poise refills during a windup:** a test that sets low poise and then swings must also set
  `_poise_wait`, or the meter can refill before the blade lands.
- **Tuning the AI:** the free-fight check counts swings and dodges over 14 s with a seeded `rng`. Changing
  the AI's chances can change those counts.
