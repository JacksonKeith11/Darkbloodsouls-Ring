# Sound and effects

`scripts/sfx.gd` (autoload `Sfx`), `tools/make_sounds.py` (writes `assets/sfx/*.wav`) and
`scripts/fx.gd` (class `Fx`, particle bursts and gun effects).

## Sound

- **Synthesised:** `make_sounds.py` builds every sound from noise, filters, sine sweeps and envelopes,
  using the standard library only. It's seeded, so the output is identical every run. Numbered files
  (`footstep_1.wav`...) are variants picked at random.
- **Registry:** `Sfx.SOUNDS` maps each name to its variant count (0 for a single unnumbered file).
  Exported builds can't list `res://` folders, so every sound must be listed there.
- **Playing:**
  - `Sfx.play(name, at, volume_db, pitch_jitter)`. `at` is a Node3D or a Vector3 for a positional
    sound, or null for a flat one (menus, banners).
  - Players are pooled, 32 of each kind. A full pool drops the sound.
- **Volume:** everything plays on the `SFX` bus, which the settings' effects volume controls. Master
  volume is bus 0.
- **Bosses' sounds:** each boss maps its slots to names in its `sounds` dictionary (see
  [golem.md](golem.md)). The Executioner's are `exec_growl` (a low metallic snarl), `chain_rattle` (its
  windups) and `metal_clank_1`–`3` (hits on its armour). The Clockwork Knight's: `gear_ratchet` (its key
  winding, the windup tell), `steam_hiss` (the charge and the overclock) and `clock_chime` (waking, death).

## Music

- **Synthesised too:** `tools/make_music.py` writes `assets/music/*.wav`: 32 s loops at 22.05 kHz, built
  from additive instruments (pads, a formant choir, brass, bowed strings, organ, bells, drums, timpani,
  snare) placed on a loop buffer that wraps notes round the end, so the loop has no seam. Seeded: the same
  every run. About 40 s to generate. Godot imports them QOA-compressed (about 290 KB each).
- **Tracks:** `title`, and per boss a base stem plus a phase-two stem (`golem` / `golem_p2`, `hunter`,
  `executioner`, `clockwork`: a ticking clock, a music box and brass, with drums, brass stabs and a choir in
  phase two). `BossData` names each boss's track (`music`).
- **Playing** (autoload `Music`, `scripts/music.gd`, on the `Music` bus with its own volume setting):
  `play(track)` crossfades (and does nothing if that track is already playing), `set_intensity(on)` fades
  the phase-two stem in or out (both stems start together, so they stay in step), `stop()`. Looping is set
  on the streams at load (`LOOP_FORWARD` over the whole length).
- **When:** the title theme on the title, boss select and loadout; silence in the arena until the boss
  wakes; its theme from `awakened` (with the layer already in if it wakes in phase two, as in Nightmare);
  the layer on `phase_changed(2)`; a fade when the fight ends. Hooked up in `main.gd` (`_bind_music()`),
  including each boss of a rush.
- **Headless, it doesn't play:** `Music` keeps its state (the track, the layer) but skips `play()` when
  headless. A stream still playing when the engine quits is "still in use at exit", and the release build's
  smoke check fails on that line. `_exit_tree()` also stops and drops everything.
- **You can't hear it here:** check a change with `ffmpeg -i x.wav -lavfi showspectrumpic=s=900x260:fscale=log x.png`
  (look for the four chord blocks and the rhythm), and the levels and loop seam with a few lines of Python.

## Effects

- **`Fx.burst(parent, at, kind, toward)`:** stone chips (`stone`), metal sparks (`sparks`, on the
  Executioner), the knight's blood (`blood`), a critical spray with a flash of light (`crit`), or the
  quickstep haze (`mist`).
- **Gun:** `Fx.muzzle()` and `Fx.tracer()`.
- **Golem:** `Fx.dust()` for the golem's impacts.
- **`Fx.soft_dot()`:** the shared round fading sprite for mist, flames and ash. Don't modify the
  returned texture; it's shared.
- **Cleanup:** each burst is a one-shot `CPUParticles3D` freed by a timer shortly after its lifetime.

## Gotchas

- **Missing files:** a missing `.wav` is reported with `push_error` at startup. The combat test also
  checks that every sound loads.
- **You can't hear anything in a cloud session.** Check a new sound's shape with
  `ffmpeg -i x.wav -lavfi showspectrumpic=s=600x300 x.png`.
- **Positional sounds:** they use inverse-distance attenuation with `unit_size` 8, so they stay audible
  across the arena. Lower `volume_db` rather than the distance for quieter sounds.
- **Test exit noise:** the test quits while sounds still play. That's what the "AudioStreamPlaybackWAV
  leaked" and "resources still in use" lines at its exit are; they're harmless.
