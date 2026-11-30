# Camera and input

`scripts/camera_rig.gd` (class `CameraRig`), the rig nodes in `scenes/main.tscn`
(CameraRig → Yaw → Pitch → SpringArm3D → Camera3D), and `scripts/inputs.gd` (autoload `Inputs`).

## Input

- **Registered in code:** every action is added in `inputs.gd`, keyboard/mouse and gamepad side by side,
  so the bindings read clearly in git. `project.godot` has no input map.
- **Gamepad names:** buttons use Godot's Xbox-style names (B is the right face button, RB the right
  bumper). Triggers are axes (`heavy_attack` on RT, `shoot` on LT).
- **Read elsewhere:**
  - The heavy attack on keyboard is Shift + left click, read in `player.gd` with
    `is_physical_key_pressed(KEY_SHIFT)`, not as an action.
  - Mouse look is read from `InputEventMouseMotion` in the camera rig.
- **Changing a binding:** change it here, then update the Controls page in `menus.gd` and the README's
  controls table.

## Camera

- **Free:**
  - The mouse or right stick orbits, with pitch clamped to `min_pitch_deg`..`max_pitch_deg`.
  - The rig follows the player's interpolated position.
  - Lock-on pressed with nothing to lock onto swings the camera behind the knight (`recenter()`).
- **Locked on:**
  - The camera eases its yaw and pitch toward the target's lock point and pulls back to `lock_distance`.
  - A right-stick flick past 0.75 switches target.
- **Cinematic** (title screen): it orbits slowly round `cinematic_center`.
- **Shake:** `Game.shake()` requests shake, applied as random `h_offset` / `v_offset` decaying over time.
- **Movement axes:** `yaw_basis()` gives the player its camera-relative movement directions.

## Gotchas

- **Process order:** the rig is `top_level` with physics interpolation off, and runs in `_process`. It
  reads the player through `get_global_transform_interpolated()`, or it judders at high frame rates.
- **Spring arm:** it excludes the player's body. Anything else it hits (the boundary wall is layer 1)
  pulls the camera in.
- **Recapturing the mouse:** clicking into the window during the fight recaptures it. Headless runs skip
  every `Input.mouse_mode` change.
