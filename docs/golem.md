# The golem (the Mossbound Colossus)

`scripts/golem.gd` (class `Golem`), `scenes/golem.tscn`, the model in `assets/golem/golem.glb`
(built by `assets/golem/source/build_golem.py`). The README lists its moves, damage and phase two.

## How it works

- **States:** DORMANT (until the player comes within `aggro_range`, or hits it), CHASE, ATTACK,
  RECOVER, STAGGERED and DEAD.
- **The attack table** (`attacks`) is data. Each move has:
  - `range` (m), `angle` (degrees off its nose), `weight`, `cooldown` and the first `phase` it appears in.
  - `track_until` / `track_rate`: it turns to follow you until this frame, then commits, so a late
    sideways roll works.
  - `windows`: the frames each hitbox is live.
  - `impact` / `whoosh`: frames for the big moment and the swing sound.
  - Optional:
    - `hold` freezes the windup (the delayed slam).
    - `move` drives it forward (the charge).
    - `chain` continues into another move.
    - `steps` are footfall frames.
    - `parry` is the frames a gunshot parries it.
    - `glow_until` swells the core.
- **Choosing:** every `think_interval`, `choose_attack(dist, angle)` builds weighted options from the
  moves that fit. It then adjusts the weights:
  - Standing behind it makes Stomp ×10.
  - Two or more recent dodges make DelayedSlam ×4.
  - Drinking makes the punishes ×3.
  - Burst is ×2 up close.
  - A move used twice running is ×0.25.
  - Beyond 5.2 m it may just keep walking.
- **Targets:** `target` is the knight it's after; `players` is everyone (main.gd fills it).
  - `_pick_target()` re-picks every 1.5 s, or at once when its knight falls. It goes for the nearest
    living knight, favouring recent damage (`_threat`, which decays).
  - A 2 m margin stops it flip-flopping between two knights.
  - `set_target()` also points the head-look at the new knight and clears what it learned about the old
    one (recent rolls, time spent behind it).
- **Personal space:** crowding its front makes it back off for up to 1.2 s (`_wants_space`).
- **Hitboxes and hurtboxes** are built in `_build_boxes()` from `hitbox_defs` and `hurtbox_defs`.
  - They hang on `BoneAttachment3D`s, or on the golem itself when `bone` is `""`.
  - Every hitbox of one attack shares `_attack_token`, so a fist and its shockwave count as one hit.
- **Poise:** each hit takes its `poise_damage`. At zero, `_break_poise()` drops it to one knee
  (STAGGERED, the `Stagger` animation). A critical hit can land during frames `crit_window`. Poise
  refills after `poise_regen_delay` seconds untouched.
- **Parry:** `on_shot()` within `parry_range` during a `parry` window also calls `_break_poise()`.
  - **The tell:** during that window `_attack()` multiplies the glow by 2.2, so the core, joints and
    crystals flare while a shot would parry.
  - `_break_poise()` resets the glow, because a parry lands mid-flare.
- **Phase two** starts at `phase_two_at` of its health. `_check_phase()` only sets `_phase_pending`, and
  the switch happens at the next CHASE or RECOVER, so it never cuts an attack short. It roars (a shove
  with no stagger to its poise), glows hotter, and moves faster. It shortens recovery, chains more and
  adds the Burst.
- **Hit reactions** (`_react`, `_try_flinch`, `_flinch`): a hit doing `flinch_damage` (70) or `flinch_poise`
  (30) is heavy. Every hit shoves the model away from the blow (`_recoil`, 0.07 m; 0.22 m when heavy), and a
  heavy one jolts it: the animation holds for `jolt_time` (0.08 s), even mid-attack, which delays the attack's
  frames by as much. Between attacks (CHASE or RECOVER), a heavy hit makes it flinch: the FLINCH state plays
  `FlinchR` or `FlinchL` (struck from its right or left, `_side_of`), then a short recovery, and not again for
  `flinch_cooldown` (4 s). Attacks are never interrupted, and a poise break wins over a flinch. The host
  decides flinches and sends `net_event("flinch", side)`; replicas run `_react` themselves for the hits they
  forward, so the shove and jolt show where the blow was struck. Bosses with no Flinch clips warn and skip it.
- **Feel:**
  - `head_look` (a `LookAtModifier3D`) turns its head toward `player.head_point` while it chases,
    recovers or attacks, and eases off when it's dormant, kneeling or dead.
  - A hit nudges the model 7 cm away from the blow (`_recoil()`) and blinks it with a warm overlay
    (`_flash()`). The overlay is additive: a blended one, even at 30%, flattened the model into a tan
    silhouette under the night lighting.

## Hooks for bosses built on it

The Executioner extends `Golem` (see [executioner.md](executioner.md)). What a subclass can change:

- **Data:** `attacks`, `hitbox_defs`, `hurtbox_defs` and the stats. Set them in `_init()`, which runs
  before `_ready()` builds the boxes.
- **`sounds`:** a map from the golem's sound slots (`wake`, `roar`, `windup`, `charge`, `whoosh`, `step`,
  `death`, `struck`) to sound names.
- **`hit_kind`:** what the player's hits throw (see `_hit_effect` in [player.md](player.md)).
- **`_weight(key, w, dist)`:** the situational weights. The golem's own (Stomp behind it, DelayedSlam
  after rolls, punishing a drink, Burst up close) live in its version.
- **`_attack_extra(a, frame, delta)`:** called every frame of an attack after the windows are set, for
  motion the table can't describe (the chain spin).
- **`_death_motion()`:** what the body does when it dies.
- **`_hit_scale(hurt, from)`:** multipliers (damage, poise) on a hit by where it struck, applied in
  `take_hit()` before a replica forwards it. Each hurtbox carries its def's `"tag"` as meta (`get_meta("tag")`),
  so a subclass can tell a weak spot apart (the Clockwork Knight's shield and key, [clockwork.md](clockwork.md)).
- **`apply_nightmare()`** (Nightmare mode, called by `main.gd` before the party scaling): health ×1.35,
  hitbox damage ×1.3, phase-two pace ×1.1, and `_phase_pending` set when it wakes (host only; replicas get
  phase two from the host). The Hunter has its own version (damage_scale, think_interval).
- **`net_event(kind, data)` / `apply_net_event()`:** a boss-specific message from the host's boss to the
  replicas, relayed by `BossNet` (the Executioner's mark).

## Adding a move

1. Add an action to `build_golem.py` and regenerate (see [assets.md](assets.md)).
2. Add an entry to `attacks` with frame numbers read from that action (30 fps).
3. Add any new hitboxes to `hitbox_defs`. `tests/combat_test.gd` checks the hitbox count.
4. Add a situational weight in `choose_attack()` if it needs one, and a check to the combat test.

## Gotchas

- **Animation keys are gameplay:**
  - The hitboxes and hurtboxes ride the bones, so a pose change moves what can hit and be hit.
  - The recovery after each attack is the player's punish window, so keep the arms' path back to rest
    as it is (a recovery key on the sweep made counterattacks miss).
  - Polish idles and the moments after recoveries freely.
- **Reading frames:** phase two scales animation speed (`_speed()`). Read frames from
  `anim.current_animation_position * FPS`, never from elapsed time.
- **Roar:** its `weight` is 0, so the AI never picks it. It's started by `_enter_phase_two()`.
- **`reset_fight()`** is for the tests. It restores health, poise and phase but not a dead golem's
  state, model pose or hurtboxes.
- **Death:** `_die()` removes it from the `lock_target` group and turns its hurtboxes off. Anything that
  targets it must check `is_alive()`.
- **Critical hits:** `begin_critical()` pauses the kneel and `end_critical()` resumes it past the
  window. `receive_critical()` can kill it in between, so `end_critical()` must tolerate DEAD (it does).
