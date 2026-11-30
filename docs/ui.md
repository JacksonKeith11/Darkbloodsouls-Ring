# Game flow, menus, HUD and settings

`scripts/main.gd` (the flow), `scripts/menus.gd` (every menu screen), `scripts/hud.gd` and
`scripts/stat_bar.gd` (the fight HUD), `scripts/game.gd` (autoload `Game`: settings, hit-stop, shake) and
`scripts/ui_style.gd` (class `UiStyle`, shared look). All the UI is built in code; there are no
`.tscn` UI scenes.

## Flow

```
TITLE ──Fight──▶ LOADOUT ──pick──▶ FIGHT ──death / victory──▶ OVER ──attack or roll──▶ LOADOUT
  ▲                 │ Esc/B (no title behind it)                │ Esc ▶ pause menu
  └─────────────────┴────────── Quit to title (reloads the scene) ◀┘
```

- **`main.gd` holds the phase** (TITLE, LOADOUT, FIGHT, OVER) and listens to the menus' signals.
- **Reloading:** retry, restart and quit to title all call `reload_current_scene()`. `Game.skip_title`
  decides whether the reload opens on the title or the loadout. `Game.weapon_index` keeps the last pick.
- **Pause** works in FIGHT and OVER, so after the fight there's still a way to the title or out of the
  game. Alt-tabbing away pauses too.
- **Back from the loadout:** opened after a retry, the loadout has no title in its history. There,
  Esc or B emits `title_requested`.

## Menus

- **Screens:** `_screen(name)` builds a dimmed full-screen panel with a centred column. `show_screen()`
  pushes history, and `back()` pops it.
- **Focus:** the first focusable control takes focus, so menus work with a pad. W/S and the left stick
  move focus as well as the arrows and D-pad, and keys 1–4 pick a loadout weapon.
- **Paused:** the node runs with `PROCESS_MODE_ALWAYS`.
- **Controls page:** the only place the bindings are listed (the HUD doesn't show them). Update its rows
  in `_build_controls()` with any change in `scripts/inputs.gd`.
- **Settings:**
  - Sliders and check buttons write straight to `Game.set_setting()`, which applies and saves at once.
  - Volumes show as percentages and the rest as multipliers. Check buttons say On or Off, because the
    styled box hides Godot's switch graphic.

## HUD

- **Layout:**
  - Top left: health (rally drawn in orange after the fill), stamina, the blood bar, flasks and
    bullets, the weapon form, the skill line and the buff timer.
  - Bottom: the boss bar, which appears when the golem wakes.
- **The reticle** is drawn at the lock target's lock point every frame.
- **`StatBar`:** a souls-style bar with a pale trail for the chunk just lost. It also draws `extra` (rally)
  and a `mark` tick (the blood bar's tick is the current skill's cost).
- **Refused presses:** `player.refused(reason)` flashes the blood bar, the bullets line or the flask line
  red, with a quiet click.
- **Endings:** the banner ("YOU DIED" / "GREAT ENEMY FELLED") runs on a tween, so it pauses with the
  game and dies with the scene. Only the first ending shows; a wave can still kill the golem after you
  die.

## Game autoload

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
