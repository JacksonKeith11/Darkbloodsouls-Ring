# Game flow, menus, HUD and settings

`scripts/main.gd` (the flow), `scripts/menus.gd` (every menu screen), `scripts/hud.gd` and
`scripts/stat_bar.gd` (the fight HUD), `scripts/game.gd` (autoload `Game`: settings, hit-stop, shake) and
`scripts/ui_style.gd` (class `UiStyle`, shared look). All the UI is built in code; there are no
`.tscn` UI scenes.

## Flow

```
TITLE ──Fight──▶ BOSS SELECT ──same boss──▶ LOADOUT ──pick──▶ FIGHT ──death / victory──▶ OVER
                     │ other boss: reload ──▶ LOADOUT                                    │ attack or roll
  ▲                  ▲                         │ Esc/B (nothing behind it) ◀─────────────┘ ▶ LOADOUT
  └── Esc/B (nothing behind it) ◀──────────────┘                     Esc ▶ pause menu (also in OVER)
```

- **`main.gd` holds the phase** (TITLE, LOADOUT, FIGHT, OVER) and listens to the menus' signals.
- **Reloading:** retry, restart and quit to title all call `reload_current_scene()`. `Game.skip_title`
  decides whether the reload opens on the title or the loadout. `Game.weapon_index` keeps the last pick.
- **Online:** Online co-op on the title leads to the online screen (name, address, port, Host or Join),
  then the lobby. The flow from there is in [online.md](online.md).
- **The party:** `players` holds every knight; `player` is the one this machine controls
  (`Game.local_player`).
  - `_bind_party()` hands the list to the boss and scales its health: +75% per extra knight. Call it
    again when the party changes. The HUD's damage count ignores the rescale.
  - `_end_fight()` decides the outcome: lost when every knight is down, won when the boss falls. The
    first ending counts, so a boss felled after the last knight fell isn't marked felled.
  - A knight who falls while others fight on watches through a teammate's camera
    (`camera_rig.player`).
  - The HUD shows the banner when told to (`show_outcome()`).
- **Pause** works in FIGHT and OVER, so after the fight there's still a way to the title or out of the
  game. Alt-tabbing away pauses too.
- **Back with nothing behind:** opened after a retry (or a boss reload), the loadout has no history.
  There, Esc or B shows the boss select, and from there `title_requested` reloads to the title.
- **Modes:** `Game.mode` (Normal, Nightmare, Unhealing; `BossData.MODES`) and `Game.rush` survive reloads.
  `_apply_mode()` runs before `_bind_party()`: Nightmare calls the boss's `apply_nightmare()` (so the party
  scaling multiplies the tougher health), Unhealing empties every knight's flasks. Felled records are saved
  per mode under `BossData.felled_key(id, mode)` (`golem`, `golem:nightmare`, `rush`...).
- **Boss Rush** (offline): the boss select's card after the bosses sets `Game.rush` and starts from
  `BossData.ORDER[0]`. When a boss dies mid-rush, `_on_boss_died()` calls `_next_rush_boss()` instead of
  ending the fight: `hud.show_interlude()` shows "GREAT ENEMY FELLED / 1 of 3", and after `RUSH_BREATHER`
  (a tween owned by main) the next boss is instanced where the first stood, the knights get their health
  back (not their flasks), and the HUD and party rebind. A retry restarts the rush. `rush_stage` says which
  boss is up.
- **The boss:** `main.gd` spawns the boss `Game.boss_id` names (see [hunter.md](hunter.md)) and calls
  `hud.bind_boss()`. Choosing the boss already in the arena goes straight to the loadout; another one
  reloads the scene.

## Menus

- **The title's version line** shows this build's version and the updater's news (checking, up to date, a
  newer version with an "Update" button, a download's progress); `_show_update_state()` follows
  `Updater.state_changed`.
- **Look:** each screen fades in as it opens (`show_screen`), and every screen title has a gold rule with a
  diamond under it (`_divider()`).

- **Screens:** `_screen(name)` builds a dimmed full-screen panel with a centred column. `show_screen()`
  pushes history, and `back()` pops it.
- **Focus:** the first focusable control takes focus, so menus work with a pad. W/S and the left stick
  move focus as well as the arrows and D-pad, and keys 1–4 pick a loadout weapon.
- **Paused:** the node runs with `PROCESS_MODE_ALWAYS`.
- **Controls page:** the only place the bindings are listed (the HUD doesn't show them). Update its rows
  in `_build_controls()` with any change in `scripts/inputs.gd`.
- **Settings:**
  - Sliders and check buttons write straight to `Game.set_setting()`, which applies and saves at once.
  - Volumes: master (bus 0), effects (`SFX`) and music (`Music`, created by the `Music` autoload, which loads
    before `Game` so the bus exists when the settings apply).
  - Volumes show as percentages and the rest as multipliers. Check buttons say On or Off, because the
    styled box hides Godot's switch graphic.

## HUD

- **The boss bar** belongs to whatever `bind_boss()` was given: its `display_name`, health and signals.
  `_on_boss_health()` adds each drop in health to a running count at the end of the bar (`boss_damage`).
  The count fades 1.6 s after the last hit. A heal (the Hunter's flask) isn't counted.
- **The title card** (`boss_title`): the boss's name fades in across the screen when it wakes, and out again.
- **The vignette** is a radial gradient behind the rest of the HUD. It flashes when the player's health
  drops and pulses below 40% health, at full strength from 15%.

- **Layout:**
  - Top left: health (rally drawn in orange after the fill), stamina and the blood bar; under them the
    quick items (the flask and the bullets) and beside those the weapon form, the skill line and the buff
    timer.
  - Bottom: the boss bar, which appears when the golem wakes.
- **The reticle** is drawn at the lock target's lock point every frame.
- **Quick items** (`ItemSlot`, `scripts/item_slot.gd`): framed 64 px slots drawn in code (no textures): a glass
  flask glowing amber while charges remain, with a pip per charge under the frame, and three quicksilver
  bullets in brass cases; the count sits bottom right. `set_count()` pulses the slot (bigger for a refill,
  smaller for a use); `set_stowed()` greys the bullets out with "holstered" when the form puts the gun away;
  `flash()` is the red refusal. `draw_string` only right-aligns with a width, so the count's box spans the slot.
- **`StatBar`:** the fill has a lit top edge, a shaded bottom and a bright leading edge.
- **`StatBar`:** a souls-style bar with a pale trail for the chunk just lost. It also draws `extra` (rally)
  and a `mark` tick (the blood bar's tick is the current skill's cost).
- **Refused presses:** `player.refused(reason)` flashes the blood bar, the bullets line or the flask line
  red, with a quiet click.
- **Endings:** the banner ("YOU DIED" / "GREAT ENEMY FELLED") runs on a tween, so it pauses with the
  game and dies with the scene. Only the first ending shows; a wave can still kill the golem after you
  die.

## Game autoload

- **Felled bosses:** `Game.felled` (id → true) is saved in the same file, under `[felled]`.
  `mark_felled()` is called when a boss dies, and the boss select marks those bosses. Tests that kill a
  boss restore it afterwards, so a test run doesn't mark the player's save.
- **Settings:** `settings` holds the values, with `DEFAULTS` as the schema. They're saved to
  `user://settings.cfg`, and a value of the wrong type is ignored with a warning. A new setting needs a
  default here, a row in `_build_settings()` and its effect in `apply_settings()` or where it's read.
- **`hit_stop(duration)`** sets `Engine.time_scale` low for a moment. Overlapping calls are resolved by a
  token, and `main.gd` resets the time scale on load.
- **`shake(strength)`** is scaled by the camera-shake setting and handled by the camera rig.

## Gotchas

- **Pausing:** `main.gd` pauses the whole tree. Only nodes with `PROCESS_MODE_ALWAYS` keep running:
  menus, `Game` and `Sfx`.
- **Awaiting timers:** don't `await` a timer in a node that a reload can free mid-wait. Use a tween
  owned by the node instead.
- **Fonts:** use `UiStyle.serif()` for the title face, not a new `SystemFont` per script.
- **The window title** is `config/name` in `project.godot`. It also names the `user://` folder, so
  renaming the game resets players' saved settings.
