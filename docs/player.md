# The player knight

`scripts/player.gd` (class `Player`), `scenes/player.tscn`, the model in `assets/knight/knight.glb`.
Weapons, skills and the gun have their own doc ([weapons.md](weapons.md)); this one covers the state
machine, movement, dodging, stamina, health, rally, the flask, critical hits and targeting. Design
numbers are exported variables (grouped in the inspector) and listed in the README.

## How it works

- **One state machine owns every timing.** `State` is MOVE, ROLL, BACKSTEP, QUICKSTEP, ATTACK, SHOOT,
  TRANSFORM, DRINK, CRITICAL, STAGGER or DEAD. `_physics_process` ticks the input, stamina, rally, buff
  and lock, then calls `_state_<name>()`. `_enter(state)` resets `state_time`.
- **Input is buffered.** `_read_buttons()` turns presses into `request(action)`. A request is held for
  `input_buffer` seconds, and each state calls `_try_actions(allow_roll, allow_attack, in_combo)` from
  the moment it can be cancelled. During an attack, a press for the next attack, heavy, transform, skill or
  shot doesn't count down: it's held until the swing lets it out (souls-style queuing). Rolls always use
  the plain buffer. Tests drive the player the same way, with `player.request(&"roll")`.
- **Refused presses.** `request()` drops an action that can never start (no blood for the skill, no
  bullets, gun holstered by a two-handed form, empty flask) and emits `refused(reason)`. The HUD flashes
  the readout that explains it. Add a case to `_lacking()` for any new resource-gated action.
- **Roll on release.** A tap shorter than `tap_window` rolls when Space/B is released; holding sprints.
  `roll_on_press` switches to rolling on press.
- **Bloodborne's dodge** (`_dodge()`): not locked on, it rolls, or backsteps with no stick input. Locked
  on, it quicksteps (left, right or back), unless you push within `quickstep_forward_cone_deg` of the
  target, which still rolls. `quickstep_when_locked` turns quicksteps off.
- **Travel curve.** Rolls, quicksteps and backsteps use `_travel()`: fast out of the gate, easing to a
  stop, scaled to cover the exact distance.
- **Stamina** regenerates only in MOVE, TRANSFORM, DRINK and STAGGER, after `regen_delay` (longer if it ran
  dry). Actions need stamina above zero, not the full cost, as in the Souls games.
- **Rally:** `take_hit()` sets `rally` to the damage just taken (replacing any older rally). It holds for
  `rally_hold` seconds, then drains. Damage you deal (`_on_damage_dealt`) wins some back. The flask
  caps rally so health plus rally never exceeds the maximum.
- **Critical hits:** an attack press near an enemy whose `crit_open()` is true starts CRITICAL instead
  of a swing. The player glides to `get_crit_point()`, deals `critical_damage` at `critical_hit_at`,
  and calls `begin_critical()` / `end_critical()` on the target around it.
- **Lock-on and targeting:** `toggle_lock()` scores enemies in the `lock_target` group by angle from the
  camera and distance. `switch_target(±1)` picks the next one left or right on screen.
  Not locked on, attacks and shots soft-lock (`_soft_target`) toward an enemy near where you're
  pushing. Targets need `get_lock_point()` and `is_alive()`.
- **Deflect:** `deflect()` (called by a boss's shield, on the attacking knight's machine): an unarmoured
  swing rebounds into a `deflect_time` (0.45 s) stagger, with sparks and a clank.
- **Hyper armour:** `take_hit()` asks `is_armored_against(stagger)` first. An armoured move takes the damage
  and rally but keeps swinging (no knockback, turn or stagger); it emits `hurt` with `armored`. See
  [weapons.md](weapons.md).
- **Attacks out of movement:** `_try_actions()` runs in the dodge states too, so an attack press in a roll's,
  quickstep's or backstep's cancel window, or while sprinting, becomes that form's dodge or sprint attack
  (`_start_dodge_attack()`).
- **Hit effects:** `_hit_effect(hurt, at, toward, heavy)` plays what a blow, wave or bullet does on
  contact, by the target's `hit_kind`: `&"stone"` throws chips and a stone clack (the golem), `&"metal"`
  throws sparks and a clank (the Executioner), and anything else nothing (a knight plays its own blood
  and hurt sound in `take_hit()`). A new boss material needs a case there.
- **Marked for execution:** `set_marked(on, mult)` sets `marked` and `damage_taken_mult` (which
  `take_hit()` applies), shows a red ring over the head, and emits `marked_changed`, which the HUD
  shows. The Executioner calls it (see [executioner.md](executioner.md)).
- **Blending:** `_play(name, backwards, blend)` crossfades. Locomotion uses `LOCOMOTION_BLEND` (0.18 s);
  an attack blends in over half its windup (0.06–0.14 s), so a combo's swings flow without losing the
  anticipation. Repeating the clip already playing (lash after lash) would snap back to frame 0, because
  an AnimationPlayer can't crossfade a clip into itself, so `_add_twin_clips()` copies every attack clip
  as `<name>_b` and `_play` alternates between the two. `_anim_name` keeps the plain name.
- **Strafing:** locked on, `_strafe_direction()` picks one of eight clips by the movement's angle: Run,
  StrafeFR, StrafeR, StrafeBR, Back (Run reversed), StrafeBL, StrafeL, StrafeFL (and `TwoH_` versions).
  The diagonals are built in `build_knight.py` by blending the run's and the strafe's leg poses.
- **Animation sync.** `_play(name)` starts an animation (once). `_sync(name, state_marks, anim_marks)` sets
  the playback rate piecewise so each phase of the move lines up with the animation's keyframes, and
  seeks if it drifts by more than 0.05 s. Change a timing and the animation stretches to match.
  `_anim_prefix()` gives two-handed forms their own idle, run, strafe and quickstep animations.

- **Secondary motion** (`_build_secondary_motion()`) runs as skeleton modifiers on top of the animation:
  - `cape` is a `SpringBoneSimulator3D` on `cape.1`–`cape.3`. It collides with capsules on the thighs and
    spine and a sphere on the hips. `cape_stiffness`, `cape_drag` and `cape_gravity` tune it. Upside down
    in a roll it's nearly 180° from its rest pose relative to the torso, which is correct: it's hanging.
  - `head_look` is a `LookAtModifier3D` on the head, aimed at `_look_target`, which follows the lock point.
    Its influence eases to 1 while locked on and upright (MOVE, ATTACK, SHOOT, DRINK, TRANSFORM), and to 0
    otherwise.
  - `head_point` is a marker at head height that enemies look at.

- **Reused by the Fallen Hunter** ([hunter.md](hunter.md)), which extends `Player`. These hooks exist for it:
  - `target_mask`: the hurtbox layers the weapon, gun and waves hit (16 for you, 8 for the Hunter).
  - `damage_scale`.
  - `get_lock_point()`.
  - `on_shot()`: a shot during your attack's windup staggers you for `shot_stagger_time`.
  - Overridable `_read_buttons()`, `_move_input()`, `_find_crit_target()` and `_start_attack()`.
  - Keep player-only behaviour out of shared paths, or override it in `hunter.gd`.

- **Online** ([online.md](online.md)):
  - Every move emits `action_started` where it begins, and `apply_action()` replays it on replicas
    (`net_puppet`).
  - `net_snapshot()` / `apply_snapshot()` / `_net_correct()` keep a replica where its owner says.
  - A replica never takes hits (its owner decides) and doesn't tell the boss about critical hits.

## Directives

- Gameplay timings live in the exported variables and `WeaponData`, never in the animations.
- Every state that moves the knight sets `velocity.x/z` itself. Gravity and `move_and_slide()` run
  once at the end of `_physics_process`.
- Signals (`health_changed`, `stamina_changed`, `blood_changed`, `refused`...) are the HUD's only source.
  Emit one whenever the value changes, including resets (see `_end_buff()`).

## Gotchas

- `var to := lock_target.get_lock_point() - global_position` fails type inference, because `lock_target`
  is a `Node3D`. Write `var to: Vector3 = ...`.
- I-frames are measured from the state's start (`is_invulnerable()`), so lengthening a roll's move time
  doesn't move its i-frames.
- `take_hit()` turns the knight to face the blow and cancels the weapon hitbox. A stagger-0 hit (none
  exist yet) wouldn't interrupt the current state.
- **Reading modifier output:** a skeleton modifier's result isn't in `get_bone_pose*()` outside its
  `modification_processed` signal; read there (see the cape check in the combat test). Don't call
  `get_bone_global_pose()` from `skeleton_updated`.
- **Bone axes:** the knight's head (and the golem's) faces +Z in skeleton space, because the scene turns
  the model 180°. That's why the look-at uses `BONE_AXIS_PLUS_Z`.
- `input_enabled` is off on the title and loadout screens and for 0.2 s after a weapon is chosen, so
  the confirming press doesn't also attack.

## Tests

`tests/combat_test.gd` covers rolls and i-frames, the quickstep, the backstep, stamina, rally, the
flask, critical hits, soft-lock and target switching. `_reset(distance, weapon, form, behind)` puts
both fighters back in a known state before each check.
