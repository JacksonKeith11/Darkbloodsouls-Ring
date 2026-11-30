extends Node
## Registers every input action in code, keyboard/mouse and gamepad side by side.
## Gamepad buttons use Godot's Xbox-style names (B = right face button, RB = right bumper).

const DEADZONE := 0.2


func _ready() -> void:
	# movement: WASD / arrows, left stick
	_keys("move_forward", [KEY_W, KEY_UP])
	_keys("move_back", [KEY_S, KEY_DOWN])
	_keys("move_left", [KEY_A, KEY_LEFT])
	_keys("move_right", [KEY_D, KEY_RIGHT])
	_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)
	_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	# camera: mouse (handled in CameraRig), right stick
	_axis("cam_left", JOY_AXIS_RIGHT_X, -1.0)
	_axis("cam_right", JOY_AXIS_RIGHT_X, 1.0)
	_axis("cam_up", JOY_AXIS_RIGHT_Y, -1.0)
	_axis("cam_down", JOY_AXIS_RIGHT_Y, 1.0)
	# roll (tap) / sprint (hold): Space, B
	_keys("roll", [KEY_SPACE])
	_button("roll", JOY_BUTTON_B)
	# light attack: left mouse, RB
	_mouse("attack", MOUSE_BUTTON_LEFT)
	_button("attack", JOY_BUTTON_RIGHT_SHOULDER)
	# heavy attack: Shift + left mouse (read in player.gd), RT
	_axis("heavy_attack", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	# transform the trick weapon: right mouse or F, LB
	_mouse("transform", MOUSE_BUTTON_RIGHT)
	_keys("transform", [KEY_F])
	_button("transform", JOY_BUTTON_LEFT_SHOULDER)
	# drink from the flask: R, X
	_keys("use_item", [KEY_R])
	_button("use_item", JOY_BUTTON_X)
	# the pistol: E, LT
	_keys("shoot", [KEY_E])
	_axis("shoot", JOY_AXIS_TRIGGER_LEFT, 1.0)
	# weapon skill: C, Y
	_keys("skill", [KEY_C])
	_button("skill", JOY_BUTTON_Y)
	# switch lock target: mouse wheel (the right stick flick is read in camera_rig.gd)
	_mouse("target_next", MOUSE_BUTTON_WHEEL_DOWN)
	_mouse("target_prev", MOUSE_BUTTON_WHEEL_UP)
	# lock on: middle mouse or Q, right stick click
	_mouse("lock_on", MOUSE_BUTTON_MIDDLE)
	_keys("lock_on", [KEY_Q])
	_button("lock_on", JOY_BUTTON_RIGHT_STICK)
	# debug: show hit/hurtboxes
	_keys("debug_boxes", [KEY_F1])
	_button("debug_boxes", JOY_BUTTON_BACK)
	# pause menu
	_keys("pause", [KEY_ESCAPE])
	_button("pause", JOY_BUTTON_START)


func _ensure(action: StringName) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, DEADZONE)


func _keys(action: StringName, keys: Array) -> void:
	_ensure(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _mouse(action: StringName, button: MouseButton) -> void:
	_ensure(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


func _button(action: StringName, button: JoyButton) -> void:
	_ensure(action)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.device = -1
	InputMap.action_add_event(action, ev)


func _axis(action: StringName, axis: JoyAxis, dir: float) -> void:
	_ensure(action)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = dir
	ev.device = -1
	InputMap.action_add_event(action, ev)
