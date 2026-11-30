class_name CameraRig
extends Node3D
## Third-person camera: free orbit with mouse / right stick, or locked on, framing the
## player in front and the target beyond. A SpringArm3D keeps it out of walls.

@export var player: Player
@export var mouse_sensitivity := 0.0022
## Right-stick turn speed, radians per second.
@export var stick_speed := 2.8
@export var follow_height := 1.6
@export var follow_sharpness := 14.0
@export var free_distance := 4.4
@export var lock_distance := 5.4
@export var min_pitch_deg := -65.0
@export var max_pitch_deg := 30.0
@export var lock_sharpness := 7.0
## How far above the target's lock point the locked camera sits, as a downward tilt.
@export var lock_tilt_deg := 12.0

var _shake := 0.0
var _flick_x := 0.0
var _recentering := false

@onready var yaw: Node3D = $Yaw
@onready var pitch: Node3D = $Yaw/Pitch
## Title screen: orbit slowly around this point instead of following the player.
var cinematic := false
var cinematic_center := Vector3(0, 2.0, -2.0)

@onready var arm: SpringArm3D = $Yaw/Pitch/Arm
@onready var camera: Camera3D = $Yaw/Pitch/Arm/Camera


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	pitch.rotation.x = -15.0 * PI / 180.0
	arm.spring_length = free_distance
	Game.shake_requested.connect(func(s: float) -> void: _shake = maxf(_shake, s))
	if player:
		arm.add_excluded_object(player.get_rid())
		global_position = player.global_position + Vector3.UP * follow_height
		yaw.rotation.y = player.model.global_rotation.y if player.is_node_ready() else 0.0


func _unhandled_input(event: InputEvent) -> void:
	if cinematic or not player or not player.input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if not _locked():
			var sens: float = mouse_sensitivity * Game.settings.mouse_sensitivity
			var invert := -1.0 if Game.settings.invert_y else 1.0
			yaw.rotation.y -= event.relative.x * sens
			_set_pitch(pitch.rotation.x - event.relative.y * sens * invert)
			_recentering = false
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			and DisplayServer.get_name() != "headless":
		# clicking back into the window during the fight recaptures the mouse
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if player == null:
		return
	if cinematic:
		global_position = global_position.lerp(cinematic_center, 1.0 - exp(-2.0 * delta))
		yaw.rotation.y += 0.1 * delta
		pitch.rotation.x = lerp_angle(pitch.rotation.x, -10.0 * PI / 180.0, 1.0 - exp(-2.0 * delta))
		arm.spring_length = lerpf(arm.spring_length, 13.0, 1.0 - exp(-2.0 * delta))
		_apply_shake(delta)
		return
	var goal := player.get_global_transform_interpolated().origin + Vector3.UP * follow_height
	global_position = global_position.lerp(goal, 1.0 - exp(-follow_sharpness * delta))

	if _locked():
		var to: Vector3 = player.lock_target.get_lock_point() - global_position
		var flat := Vector2(to.x, to.z).length()
		var want_yaw := atan2(-to.x, -to.z)
		var want_pitch := clampf(atan2(to.y, flat) - lock_tilt_deg * PI / 180.0, -40.0 * PI / 180.0, 15.0 * PI / 180.0)
		var k := 1.0 - exp(-lock_sharpness * delta)
		yaw.rotation.y = lerp_angle(yaw.rotation.y, want_yaw, k)
		pitch.rotation.x = lerp_angle(pitch.rotation.x, want_pitch, k)
		arm.spring_length = lerpf(arm.spring_length, lock_distance, k)
		_recentering = false
		# flick the right stick to switch targets
		var sx := Input.get_axis("cam_left", "cam_right") if player.input_enabled else 0.0
		if absf(sx) > 0.75 and absf(_flick_x) <= 0.75:
			player.switch_target(1 if sx > 0.0 else -1)
		_flick_x = sx
	else:
		var stick := Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down") if player.input_enabled else Vector2.ZERO
		if stick.length() > 0.0:
			_recentering = false
		var speed: float = stick_speed * Game.settings.stick_sensitivity
		var invert := -1.0 if Game.settings.invert_y else 1.0
		yaw.rotation.y -= stick.x * speed * delta
		_set_pitch(pitch.rotation.x - stick.y * speed * 0.7 * delta * invert)
		if _recentering:
			var behind := player.model.global_rotation.y
			yaw.rotation.y = lerp_angle(yaw.rotation.y, behind, 1.0 - exp(-10.0 * delta))
			pitch.rotation.x = lerp_angle(pitch.rotation.x, -15.0 * PI / 180.0, 1.0 - exp(-10.0 * delta))
			if absf(angle_difference(yaw.rotation.y, behind)) < 0.02:
				_recentering = false
		arm.spring_length = lerpf(arm.spring_length, free_distance, 1.0 - exp(-6.0 * delta))

	_apply_shake(delta)


func _apply_shake(delta: float) -> void:
	if _shake > 0.0:
		camera.h_offset = randf_range(-1.0, 1.0) * _shake * 0.25
		camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.25
		_shake = maxf(_shake - delta * 2.2, 0.0)
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0


func _set_pitch(value: float) -> void:
	pitch.rotation.x = clampf(value, min_pitch_deg * PI / 180.0, max_pitch_deg * PI / 180.0)


func _locked() -> bool:
	return player != null and player.lock_target != null


## Movement is relative to this: the camera's heading, flattened.
func yaw_basis() -> Basis:
	return Basis(Vector3.UP, yaw.global_rotation.y)


func forward() -> Vector3:
	return -yaw_basis().z


## Swing the camera behind the player (lock-on pressed with nothing to lock onto).
func recenter() -> void:
	_recentering = true
