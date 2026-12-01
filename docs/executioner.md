# The Hollow Executioner (third boss)

`scripts/executioner.gd` (class `Executioner`, extends `Golem`), `scenes/executioner.tscn`, the model in
`assets/executioner/executioner.glb` (built by `assets/executioner/source/build_executioner.py`). The
README has its numbers.

## How it works

- **It's a golem underneath.** `Executioner` extends `Golem`, so it gets everything in
  [golem.md](golem.md): the attack table, frame windows, tracking, chains, poise and the kneel, critical
  hits, gun parries with the glow tell, phase two, targets, and online replication through `BossNet`
  (which treats anything `is Golem` the same way).
- **It sets its data in `_init()`:** `attacks`, `hitbox_defs`, `hurtbox_defs`, `sounds` and the stats. That
  runs before `Golem._ready()` builds the boxes from them, so nothing in `_ready()` needs redoing.
- **The golem's hooks** that it overrides:
  - `_weight(key, w, dist)` for its situational weights: Kick ×6 under 2 m, DelayedOverhead ×4 after two
    rolls, Feint ×4 within 6 s of being shot at, Overhead and Sweep ×3 on a drinking knight, ChainSpin ×2
    beyond 4 m.
  - `_attack_extra(a, frame, delta)` drives the chain spin each frame.
  - `_death_motion()` plays its Death action (the golem freezes its tween instead).
  - `sounds` maps the golem's sound slots (`wake`, `windup`, `struck`...) to its own.
  - `hit_kind = &"metal"`: weapons strike sparks and clank off it.
- **Events:** its `apply_net_event()` handles the mark and passes anything else (a flinch) on to the golem's.
- **The tell:** its eyes and the axe's edge use the emissive Ember material, which the golem's
  `_find_glow()` picks up. The parry window flares them, just as it flares the golem's core.

## Its moves

| Move | What happens | Answer |
|---|---|---|
| Overhead | raise, pause, slam with a shockwave; may chain into a Sweep | shoot during the raise (the tell), or roll sideways late |
| DelayedOverhead | the same, held at the top for 0.75 s; favoured after two rolls | wait it out; the tell comes only after the hold |
| Feint | the overhead's raise and pause, then the axe whips round into a sideways sweep | no tell during the raise; shoot when it flares before the sweep, or roll |
| Sweep | a wide flat swing; may chain into an Overhead | roll through it or back out |
| Kick | a short front kick that knocks down; favoured when you stand on its toes | keep out of 2 m, or roll |
| ChainSpin (phase two) | flings the axe out on a chain and whirls it round, widening from 2.2 m to `chain_reach` (8 m) | roll through the axe, or stand beyond 8 m |
| Roar | the phase-two shove (never picked by the AI) | |

- **The feint and the parry:** the golem's `parry` window is per attack, so the Feint simply has none
  during its raise and one (frames 44–50) before the sweep. A shot at the raise does nothing, and the
  attack carries on.
- **The chain spin:** the hand's axe is hidden by scale keys in the ChainSpin action (frames 20–110), and
  a runtime copy (`_thrown_axe`, a box blade with an ember edge) flies on `_chain_root`. The whole body
  turns (`rotation.y`), the `orbit` hitbox and the thrown axe sit at `(0, 1.3, -radius)`, and a cylinder
  stretches from the hands to the axe. The spin rotates the boss node, which the snapshot replicates.

## The mark (co-op)

- **Picking:** with more than one knight, every `mark_every` seconds (16) it marks its target:
  `Player.set_marked(true, mark_damage)`. The knight takes `mark_damage` (1.5×) damage, a red ring turns
  over its head, and its HUD shows "Marked for execution". Teammates' names in the party list say
  "(marked: stagger the boss)".
- **Hunting:** `_pick_target()` sticks to the marked knight while it lives.
- **Ending:** after `mark_time` (12 s), when the knight falls, or on any poise break (a parry, or the
  party's hits). So the others can save the marked knight by breaking its poise.
- **Online:** the host decides. `_set_mark()` emits `net_event(&"mark", knight name)` (an empty name
  clears it), `BossNet` relays it, and replicas apply it in `apply_net_event()`. Each knight's own
  machine judges hits on it, so the client's knight needs `damage_taken_mult` set there, which this
  does. Replicas never decide a mark themselves: `_tick_mark` runs only with `ai_enabled`, and the
  replica's `_break_poise()` leaves the mark to the host's message.

## Gotchas

- **Its body is lean:** the hurtboxes are wider than the limbs (chest 0.72 m, thighs 0.3 m) so a sword
  swung from 2 m still lands. With true-to-body sizes, a knight's swing from 1.8 m passed in front of
  it. The combat test checks swings from 1.8 and 2.2 m.
- **Sweeps over the head:** the sweep's blade must come down through knight height (about 1 m) during
  its live frames. An early pose swung it 2.2–2.5 m up, over a standing knight. If a sweep check
  fails after a pose change, print the `blade` hitbox's height and horizontal distance per frame.
- **Pose conventions** are in [assets.md](assets.md). With the arm pointed forward, +X on `hand.R` tips
  the axe down and −X lifts it; the torso's forward pitch swings hanging arms back, so the overhead's
  arm needed −100° to land in front of it.
- **Test order:** `_xreset()` clears `_shot_at`, so a check of the feint weight must shoot after the
  reset.
