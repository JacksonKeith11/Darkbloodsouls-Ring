# Tests and screenshots

| File | Runs | What it does |
|---|---|---|
| `tests/combat_test.tscn` | `godot --headless --fixed-fps 60 res://tests/combat_test.tscn` | about 241 checks of combat, the AI, weapons, the UI flow and settings; exits with the failure count |
| `tests/shots.tscn` | needs a display (see below) | the menus (title, settings, controls, boss select, loadout, pause), trails, the whip, hit sparks, strafing, rally, the critical hit, and the HUD's quick items (part used, and holstered); about 4.5 minutes |
| `tests/golem_shots.tscn` | needs a display | the golem's moves and phase two |
| `tests/arena_shots.tscn` | needs a display | the arena from four angles |
| `tools/update-test.sh` | `tools/update-test.sh` | the in-game updater end to end against a local web server (see [release.md](release.md)); about 20 s |
| `tools/check.sh` | `tools/check.sh [--relay]` | everything before a push: the combat test, then the online checks; about 45 s |
| `tools/net-test.sh` (runs `tests/net_test.tscn` and `tests/net_three.tscn`) | `tools/net-test.sh [--relay] [golem\|hunter\|executioner\|clockwork]` | the online checks: a real host and clients over localhost, direct or through a relay (see [online.md](online.md)); every round at once, each on its own port (`DBR_PORT`) and room-code file, about 20 s |
| `tests/hunter_shots.tscn` | needs a display | the boss select, and the Fallen Hunter: title card, swing, parry tell, kneel, frenzy, fight, low health |
| `tests/moveset_shots.tscn` | needs a display | the knight's finishers, heavy follow-ups and roll, backstep and sprint attacks, one- and two-handed, at their live frames |
| `tests/executioner_shots.tscn` | needs a display | the Hollow Executioner: the overhead's tell and impact, the feint, sweep, kick, kneel, the chain spin, the mark, death |

## The combat test

- **Speed:** about 25 seconds (it runs as fast as the machine allows: `--fixed-fps` makes every frame a fixed
  step, not a real-time one). It must end `RESULT: 0 failure(s)` before every push. Older notes said minutes:
  those runs were on slower or busier machines. Time a run before deciding it's slow.
- **Setup:**
  - It instances `scenes/main.tscn` with `start_menus = false` (straight into the fight) and turns the
    golem's AI off.
  - It starts golem moves directly with `golem.start_attack(name)`.
- **Helpers:**
  - `_reset(distance, weapon, form, behind)` puts both fighters back in a known state.
  - `_lock(on)`, `_roll_forward()` and `_reset_golem_only()`.
  - `_seconds(t)` and `_frames(n)` count physics frames. Never time with real time.
- **Same start every time:** `_reset()` also puts the golem back at its spawn point. The free fight runs
  the AI with random choices and leaves it anywhere; checks placed relative to it used to land past the
  arena wall now and then, and fail on some runs only.
- **Driving the player:** use `player.request(&"attack")` etc., or `Input.action_press()` for held input
  (movement, a charged heavy).
- **The Fallen Hunter's checks** (`_hunter_checks()`, run alone with `-- hunter`) use a third `main.tscn`
  with `Game.boss_id = &"hunter"`. `_hreset(distance)` resets both knights. The test sets
  `Game.boss_id` back to the golem at the start and the end.
- **The Executioner's checks** (`_executioner_checks()`, run alone with `-- executioner`) work the same
  way with `_xreset(distance)`, plus `_until_frame(f)` to wait for a frame of its current animation.
  The mark check adds a second knight to that `main.tscn` and removes it after.
- **The Clockwork Knight's checks** (`_clockwork_checks()`, alone with `-- clockwork`) use `_creset(distance,
  behind)` (in front of it, or behind at its key) and `_cw_frame(f)`. The shield and key are checked with a
  fake Hitbox on a chosen hurtbox, so the numbers are exact.
- **The mode checks** (`_mode_checks()`, alone with `-- modes`) build a fresh `main.tscn` per mode with
  `_mode_main(boss, mode, rush)`, and kill rush bosses with `health = 1; _die()`. They restore `Game.felled`,
  `Game.mode`, `Game.rush` and `Game.boss_id` at the end.
- **The menu checks** use a second `main.tscn` instance (`m2`) with menus on, and a standalone
  `menus.gd` for the loadout's back button.
- **New mechanics:** add a check for each one, printed with `_check(ok, "what it proves (value)")`.

## Screenshots

```
apt-get install -y xvfb mesa-vulkan-drivers
xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver vulkan --fixed-fps 60 \
  --resolution 1280x720 res://tests/shots.tscn -- OUT_DIR
```

- **Speed:** a run takes about 2–3 minutes with software rendering.
- **Look at the PNGs:** they're the only way to see the game in a cloud session. Use them for layout and
  composition. The software renderer bands gradients and doesn't show real performance.
- **`docs/screenshots.png`** is the README's image. Regenerate it from the arena or shots sheet when the
  look changes.

## Gotchas

- **Random choices:** a check that depends on the bosses' random picks must seed them (`seed()` for `randf`,
  and its own `RandomNumberGenerator`). The golem's free fight was unseeded and fell one attack short of its
  count about one run in six.
- **The screenshot scene follows the menus:** when the flow changes (the boss select came between Fight and
  the loadout), `tests/shots.gd` must follow it, or every later shot shows the wrong screen.
- **A run that never ends** is almost always a parse error in `combat_test.gd` (a variable declared twice in
  `_ready()`'s long scope is the usual one): the script can't load, so nothing quits. Run it for a few
  seconds and read the first lines. Use a timeout when running it in the background.
- **The online rounds run together:** 11 Godot processes at once on a 4-core machine. They passed every
  time in repeated runs, but they run in real time, so on a much slower machine a check with a short
  `_until` limit could fail. Run one boss alone (`tools/net-test.sh golem`) to tell a flake from a bug.

- **Calls that reload:** calling something that reloads the scene (`_restart`, the `title_requested`
  connection in `main.gd`) from the test restarts the test itself. Test those paths on a standalone
  node or check the signal instead.
- **Known exit lines:** `Parameter "material" is null` comes from the headless dummy renderer.
  "Leaked instance: AudioStreamPlaybackWAV" and "resources still in use" come from sounds still
  playing at exit. Neither is a game bug.
- **After adding a `class_name`** script, run `godot --headless --import` first, or the test fails with
  "Identifier not declared".
