class_name Player
extends CharacterBody3D
## The player knight.
##
## Souls-style controls: roll on a tap of the roll button, sprint while it's held;
## stamina gates rolling, sprinting and attacking; a two-hit light combo; lock-on.
## Rolls and attacks are buffered, so pressing slightly early still comes out.
##
## The knight has no skeleton yet: it's built from primitives and animated procedurally
## (the Tumble node spins for the roll, SwordPivot swings for attacks).

signal health_changed(value: float, max_value: float)
signal stamina_changed(value: float, max_value: float)
signal lock_changed(target: Node3D)
signal died

enum State { MOVE, ROLL, ATTACK, STAGGER, DEAD }

const DEG := PI / 180.0

@export var camera_rig: CameraRig

@export_group("Movement")
@export var run_speed := 4.8
@export var sprint_speed := 7.2
## Walking speed while locked on (strafing).
@export var locked_speed := 3.8
@export var acceleration := 30.0
@export var turn_speed := 14.0
@export var gravity := 24.0

@export_group("Roll")
## Off: roll when the button is released after a tap, hold it to sprint (Dark Souls / Elden Ring).
## On: roll the moment it's pressed; holding afterwards still sprints.
@export var roll_on_press := false
## A press shorter than this is a roll; longer is a sprint.
@export var tap_window := 0.25
@export var roll_distance := 4.0
## Time spent travelling; the rest of roll_time is recovery.
@export var roll_move_time := 0.42
@export var roll_time := 0.56
## Invincibility window, in seconds from the start of the roll.
@export var iframes_from := 0.03
@export var iframes_to := 0.33
## From here a buffered roll or attack cancels the roll's recovery.
@export var roll_cancel_from := 0.44
@export var roll_cost := 16.0

@export_group("Stamina")
@export var max_stamina := 100.0
@export var stamina_regen := 50.0
@export var regen_delay := 0.6
@export var sprint_cost := 14.0

@export_group("Health")
@export var max_health := 100.0
@export var stagger_time := 0.45
@export var knockdown_time := 1.15

@export_group("Attack")
@export var attack_cost := 14.0
## How long an early press is remembered.
@export var input_buffer := 0.3
@export var lock_range := 24.0

## The light combo; times in seconds from the start of each swing.
var combo_steps: Array[Dictionary] = [
	{"windup": 0.20, "active": 0.12, "recovery": 0.36, "damage": 38.0, "swing": "vertical", "lunge": 2.4},
	{"windup": 0.15, "active": 0.12, "recovery": 0.42, "damage": 46.0, "swing": "horizontal", "lunge": 2.8},
]
## Sword pivot rotations (degrees): [windup peak, end of the active frames].
var swings := {
	"vertical": [Vector3(115, 0, -15), Vector3(-75, 0, 10)],
	"horizontal": [Vector3(10, -105, -20), Vector3(-5, 85, 15)],
}
var sword_rest := Vector3(-25, 0, 0) * DEG

var state := State.MOVE
var state_time := 0.0
var health: float
var stamina: float
var lock_target: Node3D = null

var _buffered := &""
var _buffer_left := 0.0
var _roll_held := -1.0
var _sprinting := false
var _sprint_spent := false
var _regen_wait := 0.0
var _roll_dir := Vector3.FORWARD
var _combo_index := 0
var _knockback := Vector3.ZERO
var _stagger_len := 0.0
var _last_hit_token := -1
var _bob := 0.0
var _body_base := Vector3.ZERO

@onready var model: Node3D = $Model
@onready var tumble: Node3D = $Model/Tumble
@onready var body: Node3D = $Model/Tumble/Body
@onready var sword_pivot: Node3D = $Model/Tumble/Body/SwordPivot
@onready var sword_hitbox: Hitbox = $Model/Tumble/Body/SwordPivot/Hitbox
@onready var hurtbox: Hurtbox = $Hurtbox


func _ready() -> void:
	health = max_health
	stamina = max_stamina
	sword_hitbox.source = self
	sword_pivot.rotation = sword_rest
	_body_base = body.position


func _physics_process(delta: float) -> void:
	state_time += delta
	_buffer_left -= delta
	if _buffer_left <= 0.0:
		_buffered = &""
	_read_buttons(delta)
	_tick_stamina(delta)
	_validate_lock()

	match state:
		State.MOVE:
			_state_move(delta)
		State.ROLL:
			_state_roll(delta)
		State.ATTACK:
			_state_attack(delta)
		State.STAGGER:
			_state_stagger(delta)
		State.DEAD:
			_state_dead(delta)

	if is_on_floor():
		velocity.y = maxf(velocity.y, -1.0)
	else:
		velocity.y -= gravity * delta
	move_and_slide()


# ------------------------------------------------------------------ input

func _read_buttons(delta: float) -> void:
	if state == State.DEAD:
		return
	if Input.is_action_just_pressed("attack"):
		request(&"attack")
	if Input.is_action_just_pressed("lock_on"):
		toggle_lock()

	if Input.is_action_just_pressed("roll"):
		_roll_held = 0.0
		_sprint_spent = false
		if roll_on_press:
			request(&"roll")
	if _roll_held >= 0.0:
		if Input.is_action_pressed("roll"):
			_roll_held += delta
		else:
			if not roll_on_press and _roll_held < tap_window:
				request(&"roll")
			_roll_held = -1.0
	_sprinting = _roll_held >= tap_window and not _sprint_spent


## Queue an action ("roll" or "attack"); it fires as soon as the current state allows.
func request(action: StringName) -> void:
	_buffered = action
	_buffer_left = input_buffer


func _move_input() -> Vector3:
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if v == Vector2.ZERO:
		return Vector3.ZERO
	var basis := camera_rig.yaw_basis() if camera_rig else Basis()
	var dir := basis * Vector3(v.x, 0.0, v.y)
	dir.y = 0.0
	return dir.normalized() * minf(v.length(), 1.0)


## Start a buffered action if this state allows it. Returns true if one started.
func _try_actions(allow_roll: bool, allow_attack: bool, next_attack := 0) -> bool:
	if _buffered == &"roll" and allow_roll and stamina > 0.0:
		_buffered = &""
		_start_roll()
		return true
	if _buffered == &"attack" and allow_attack and stamina > 0.0:
		_buffered = &""
		_start_attack(next_attack)
		return true
	return false


# ------------------------------------------------------------------ stamina

func _spend(amount: float) -> void:
	stamina = maxf(stamina - amount, 0.0)
	# running dry costs a longer wait before it refills
	_regen_wait = regen_delay * (1.6 if stamina <= 0.0 else 1.0)
	stamina_changed.emit(stamina, max_stamina)


func _tick_stamina(delta: float) -> void:
	var before := stamina
	if state == State.MOVE and _sprinting and _horizontal_speed() > 0.5:
		stamina = maxf(stamina - sprint_cost * delta, 0.0)
		_regen_wait = regen_delay * 0.5
		if stamina <= 0.0:
			_sprint_spent = true
	elif state == State.ROLL or state == State.ATTACK:
		pass
	else:
		_regen_wait -= delta
		if _regen_wait <= 0.0:
			stamina = minf(stamina + stamina_regen * delta, max_stamina)
	if stamina != before:
		stamina_changed.emit(stamina, max_stamina)


# ------------------------------------------------------------------ states

func _enter(next: State) -> void:
	state = next
	state_time = 0.0


func _state_move(delta: float) -> void:
	_reset_pose(delta)
	if _try_actions(true, true, 0):
		return
	var input := _move_input()
	var sprint := _sprinting and input.length() > 0.1 and stamina > 0.0
	var speed := run_speed
	if sprint:
		speed = sprint_speed
	elif lock_target:
		speed = locked_speed
	var hv := Vector3(velocity.x, 0.0, velocity.z).move_toward(input * speed, acceleration * delta)
	velocity.x = hv.x
	velocity.z = hv.z

	if lock_target and not sprint:
		_face_toward(lock_target.get_lock_point() - global_position, delta)
	elif input.length() > 0.1:
		_face_toward(input, delta)

	_bob += delta * hv.length() * 2.3
	body.position.y = _body_base.y + absf(sin(_bob)) * 0.05 * clampf(hv.length() / run_speed, 0.0, 1.3)
	body.rotation.x = lerpf(body.rotation.x, -0.15 * clampf(hv.length() / sprint_speed, 0.0, 1.0), 1.0 - exp(-10.0 * delta))


func _start_roll() -> void:
	_spend(roll_cost)
	var input := _move_input()
	_roll_dir = input.normalized() if input.length() > 0.1 else _facing()
	model.rotation.y = atan2(-_roll_dir.x, -_roll_dir.z)
	sword_hitbox.active = false
	_enter(State.ROLL)


func _state_roll(delta: float) -> void:
	var u := clampf(state_time / roll_move_time, 0.0, 1.0)
	# fast out of the gate, easing to a stop: speed ∝ (1 - u²), scaled so the distance comes out exact
	var speed := 0.0
	if state_time < roll_move_time:
		speed = roll_distance / roll_move_time * 1.5 * (1.0 - u * u)
	velocity.x = _roll_dir.x * speed
	velocity.z = _roll_dir.z * speed

	var travelled := 1.5 * (u - u * u * u / 3.0)  # 0..1, matches the speed curve
	tumble.rotation.x = -TAU * travelled if u < 1.0 else 0.0
	body.scale = Vector3.ONE * lerpf(1.0, 0.72, sin(PI * u))
	sword_pivot.rotation = sword_pivot.rotation.lerp(sword_rest, 1.0 - exp(-12.0 * delta))

	if state_time >= roll_cancel_from and _try_actions(true, true, 0):
		return
	if state_time >= roll_time:
		_enter(State.MOVE)


func _start_attack(index: int) -> void:
	_spend(attack_cost)
	_combo_index = index % combo_steps.size()
	var step := combo_steps[_combo_index]
	sword_hitbox.damage = step.damage
	sword_hitbox.stagger = 1
	sword_hitbox.knockback = 1.0
	sword_hitbox.token = Time.get_ticks_usec()
	if lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, 1.0, true)
	else:
		var input := _move_input()
		if input.length() > 0.1:
			_face_toward(input, 1.0, true)
	tumble.rotation.x = 0.0
	body.scale = Vector3.ONE
	_enter(State.ATTACK)


func _state_attack(delta: float) -> void:
	var step := combo_steps[_combo_index]
	var t := state_time
	var active_from: float = step.windup
	var active_to: float = step.windup + step.active
	var total: float = active_to + step.recovery

	var lunge := 0.0
	if t < active_to:
		lunge = step.lunge * (1.0 - t / active_to)
	var fwd := _facing()
	velocity.x = fwd.x * lunge
	velocity.z = fwd.z * lunge
	if t < active_from and lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, delta * 0.5)

	sword_hitbox.active = t >= active_from and t < active_to
	_pose_sword(step, t)

	# after the swing: chain the next hit, or roll out once the blade has passed
	if t >= active_to and _try_actions(t >= active_to + 0.08, true, _combo_index + 1):
		return
	if t >= total:
		sword_hitbox.active = false
		_enter(State.MOVE)


func _pose_sword(step: Dictionary, t: float) -> void:
	var peak: Vector3 = swings[step.swing][0] * DEG
	var end: Vector3 = swings[step.swing][1] * DEG
	var w: float = step.windup
	var a: float = step.active
	var rot: Vector3
	if t < w:
		rot = sword_rest.lerp(peak, 1.0 - pow(1.0 - t / w, 2.0))
	elif t < w + a:
		rot = peak.lerp(end, (t - w) / a)
	else:
		rot = end.lerp(sword_rest, smoothstep(0.0, 1.0, (t - w - a) / step.recovery))
	sword_pivot.rotation = rot


func _state_stagger(delta: float) -> void:
	var fade := maxf(0.0, 1.0 - state_time / (_stagger_len * 0.6))
	velocity.x = _knockback.x * fade
	velocity.z = _knockback.z * fade
	var u := clampf(state_time / _stagger_len, 0.0, 1.0)
	if _stagger_len >= knockdown_time:
		# knocked flat on the back, then up again
		var down := smoothstep(0.0, 0.2, u) * (1.0 - smoothstep(0.7, 1.0, u))
		tumble.rotation.x = 1.45 * down
	else:
		tumble.rotation.x = 0.4 * sin(PI * u)
	sword_pivot.rotation = sword_pivot.rotation.lerp(sword_rest, 1.0 - exp(-10.0 * delta))
	if state_time >= _stagger_len:
		_enter(State.MOVE)


func _state_dead(delta: float) -> void:
	velocity.x = lerpf(velocity.x, 0.0, 1.0 - exp(-6.0 * delta))
	velocity.z = lerpf(velocity.z, 0.0, 1.0 - exp(-6.0 * delta))
	tumble.rotation.x = lerpf(tumble.rotation.x, 1.5, 1.0 - exp(-5.0 * delta))


func _reset_pose(delta: float) -> void:
	tumble.rotation.x = 0.0
	body.scale = body.scale.lerp(Vector3.ONE, 1.0 - exp(-20.0 * delta))
	sword_pivot.rotation = sword_pivot.rotation.lerp(sword_rest, 1.0 - exp(-12.0 * delta))


# ------------------------------------------------------------------ getting hit

func is_invulnerable() -> bool:
	if state == State.ROLL:
		return state_time >= iframes_from and state_time < iframes_to
	if state == State.STAGGER and _stagger_len >= knockdown_time:
		return state_time > 0.15  # no hits while knocked down
	return state == State.DEAD


## Called by a Hurtbox. Returns false when the hit doesn't count (i-frames, same attack).
func take_hit(hitbox: Hitbox, hurt: Hurtbox) -> bool:
	if is_invulnerable():
		return false
	if hitbox.token != 0 and hitbox.token == _last_hit_token:
		return false
	_last_hit_token = hitbox.token
	health = maxf(health - hitbox.damage * hurt.damage_multiplier, 0.0)
	health_changed.emit(health, max_health)

	var away := global_position - hitbox.global_position
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else -_facing()
	_knockback = away * hitbox.knockback
	sword_hitbox.active = false
	body.scale = Vector3.ONE
	model.rotation.y = atan2(away.x, away.z)  # turn to face the blow
	Game.hit_stop(0.08)
	Game.shake(0.45 if hitbox.stagger >= 2 else 0.25)

	if health <= 0.0:
		_set_lock(null)
		_enter(State.DEAD)
		died.emit()
		return true
	if hitbox.stagger >= 2:
		_stagger_len = knockdown_time
	elif hitbox.stagger >= 1:
		_stagger_len = stagger_time
	else:
		return true
	_enter(State.STAGGER)
	return true


# ------------------------------------------------------------------ lock-on

func toggle_lock() -> void:
	if lock_target:
		_set_lock(null)
		return
	var best := _find_lock_target()
	if best:
		_set_lock(best)
	elif camera_rig:
		camera_rig.recenter()


func _find_lock_target() -> Node3D:
	var cam_fwd := camera_rig.forward() if camera_rig else _facing()
	var best: Node3D = null
	var best_score := INF
	for n in get_tree().get_nodes_in_group("lock_target"):
		if not n.has_method("get_lock_point") or not n.is_alive():
			continue
		var to: Vector3 = n.get_lock_point() - global_position
		var dist := to.length()
		if dist > lock_range:
			continue
		var flat := Vector3(to.x, 0.0, to.z).normalized()
		var angle := cam_fwd.angle_to(flat)
		if angle > 80.0 * DEG and dist > 6.0:
			continue
		var score := angle * 8.0 + dist * 0.2
		if score < best_score:
			best_score = score
			best = n
	return best


func _set_lock(target: Node3D) -> void:
	if target == lock_target:
		return
	lock_target = target
	lock_changed.emit(target)


func _validate_lock() -> void:
	if lock_target == null:
		return
	if not is_instance_valid(lock_target) or not lock_target.is_alive() \
			or global_position.distance_to(lock_target.get_lock_point()) > lock_range * 1.25:
		_set_lock(null)


# ------------------------------------------------------------------ helpers

func _facing() -> Vector3:
	var f := -model.global_basis.z
	f.y = 0.0
	return f.normalized()


func _face_toward(dir: Vector3, delta: float, instant := false) -> void:
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	var yaw := atan2(-dir.x, -dir.z)
	if instant:
		model.rotation.y = yaw
	else:
		model.rotation.y = lerp_angle(model.rotation.y, yaw, 1.0 - exp(-turn_speed * delta))


func _horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func is_alive() -> bool:
	return state != State.DEAD
