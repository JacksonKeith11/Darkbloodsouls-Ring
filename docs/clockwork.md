# The Clockwork Knight (fourth boss)

`scripts/clockwork.gd` (class `ClockworkKnight`, extends `Golem`), `scenes/clockwork.tscn`, the model in
`assets/clockwork/clockwork.glb` (built by `assets/clockwork/source/build_clockwork.py`). The README has its
numbers.

## How it works

- **A golem underneath,** like the Executioner (see [executioner.md](executioner.md)): it sets `attacks`,
  `hitbox_defs`, `hurtbox_defs`, `sounds` and its stats in `_init()`, and gets the attack table, frame
  windows, poise and kneel, critical hits, gun parries with the glow tell, phase two, targets, Nightmare and
  online replication from `golem.gd`.
- **The shield** (`shield_up()`, `blocks_from()`): the shield is up between attacks (CHASE, RECOVER,
  DORMANT) and through moves marked `"guard": true` (Thrust, Bash, Charge). A blow from within
  `guard_angle` (65°) of its front is blocked: `_hit_scale()` returns `blocked_damage` (0.15) damage and no
  poise damage. Blocking is by direction, not by a shield hurtbox, because one hit per attack goes to
  whichever hurtbox registers first, so a body hurtbox could take a swing meant for the shield.
- **Rebounds:** in `take_hit()`, a blocked blow from a knight's sword (not a shot) calls
  `Player.deflect()` on that knight: an unarmoured swing rebounds into a short stagger (`deflect_time`);
  armoured moves push through. `take_hit` runs on the attacking knight's machine, so the rebound happens
  where it's played, and replicates like any stagger.
- **The key:** a hurtbox on the chest bone at its back with `"tag": "key"` (Golem stores each hurtbox's tag
  as meta). A blow to it gets 1.5× damage and 2.5× poise damage. The visible key is built at runtime
  (`_build_key()`: a shaft and two torus loops on a BoneAttachment) and turns at `0.8 + 5 × tension`.
- **Winding:** `tension` rises from 0 to 1 over `wind_time` (45 s) while it's awake (host only; replicas
  get it in the snapshot as `tn`). `_speed()` multiplies the golem's pace by `1 + wound_pace × tension` (up
  to 1.3×), which speeds its animations and turning. A poise break in phase one unwinds it to 0. Phase two
  holds it at 1.
- **The three-cut combo:** the table allows one window per hitbox, so `blade` and `tip` are live 11–60 and
  `_attack_extra()` gates them to the cuts (`TRIPLE_CUTS`: 11–16, 31–36, 55–61), giving each cut a fresh
  token and `rearm()` so it can hit again.
- **Flinching** (the golem's hit reactions): a heavy blow to the key flinches it, and `shield_up()` is false in
  FLINCH, so its guard is down for a moment. A blocked blow never flinches it (no poise damage, a fraction of
  the damage).
- **Weights** (`_weight`): Bash ×5 under 2.2 m, Spin and Bash ×4 when someone's been behind it for a second
  (at its key), Thrust and Charge ×3 on a drinking knight, Charge ×1.5 beyond 8 m.

## Its moves

| Move | What happens | Answer |
|---|---|---|
| Thrust | draws back behind the shield and lunges; may chain into a Sweep | shoot in the draw (the tell), or sidestep late |
| Sweep | a flat cut right to left; may chain into a Thrust | roll through, or back out of its 3 m reach |
| Bash | drives the shield forward: a knockdown | keep out of 2 m, or roll |
| Triple | three cuts, the last overhead; each can hit | the third cut can be parried |
| Charge | runs at you behind the shield, sword levelled | shoot in the crouch, or roll aside |
| Burst (phase two) | the vents blow: steam all round it | back away when it gathers in |
| Spin (phase two) | two full turns with the sword held out | roll through, or stand beyond 2.7 m |
| Roar | the overclock: vents steam (never picked by the AI) | |

## Gotchas

- **The sword points up when the arm is level.** On this rig the sword bone sits about 70° forward of the
  hand's axis (like the knight's), so with the arm out the blade rises. It takes a large `hand.R` +X (55–95°)
  to bring a swing down to a knight's height. If a move stops landing after a pose change, print the
  `blade` and `tip` hitboxes' height and distance in the boss's local space per frame (the check for this is
  how the thrust, sweep and spin were fixed).
- **The left arm's rest pose is the guard.** The shield is modelled in front of a forearm that already
  crosses the body, so poses rotate the left arm relative to the guard, not to a hanging arm.
- **Shots at the shield** go through `_hit_scale` too, so a shot from in front does a fraction of its damage.
  Parries still work: `on_shot()` decides those, during the thrust's, sweep's, third cut's and charge's
  windows.
