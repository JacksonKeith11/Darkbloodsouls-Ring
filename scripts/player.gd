class_name Player
extends CharacterBody3D
## The player knight.
##
## Souls-style controls: tap roll to dodge, hold it to sprint. Dodging is Bloodborne's:
## a roll when not locked on (no stick input: backstep), and while locked on a quickstep,
## a fast low dash sideways or back (straight forward still rolls).
## stamina gates rolling, sprinting and attacking; trick weapons (scripts/weapon_data.gd)
## with a light combo, a chargeable heavy and a transform that swaps form, mid-combo as a
## transform attack; rally (win back health you just lost by hitting back); a healing
## flask; lock-on; and a critical hit on an enemy whose poise is broken.
## Early presses are buffered.
##
## The state machine owns all timings. Animations (assets/knight/knight.glb) are played in
## step with it: each move maps its phases onto its animation's keyframes, so changing a
## timing stretches the animation to match.

signal health_changed(value: float, max_value: float)
signal rally_changed(value: float)
signal stamina_changed(value: float, max_value: float)
signal flasks_changed(count: int)
signal weapon_changed(weapon: StringName, form: StringName)
signal lock_changed(target: Node3D)
signal died

enum State { MOVE, ROLL, BACKSTEP, QUICKSTEP, ATTACK, TRANSFORM, DRINK, CRITICAL, STAGGER, DEAD }

const DEG := PI / 180.0
const BLEND := 0.08

@export var camera_rig: CameraRig
## Off while the loadout screen is up.
@export var input_enabled := true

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

@export_group("Quickstep")
## Locked on, a dodge is a quickstep unless you're heading straight at the target.
@export var quickstep_when_locked := true
## Within this angle of the target, a locked-on dodge is still a roll.
@export var quickstep_forward_cone_deg := 30.0
@export var quickstep_distance := 2.7
@export var quickstep_move_time := 0.2
@export var quickstep_time := 0.36
@export var quickstep_iframes_from := 0.02
@export var quickstep_iframes_to := 0.2
@export var quickstep_cancel_from := 0.26
@export var quickstep_cost := 13.0

@export_group("Backstep")
@export var backstep_distance := 1.8
@export var backstep_move_time := 0.25
@export var backstep_time := 0.35
@export var backstep_iframes_to := 0.2
@export var backstep_cancel_from := 0.3
@export var backstep_cost := 10.0

@export_group("Stamina")
@export var max_stamina := 100.0
@export var stamina_regen := 50.0
@export var regen_delay := 0.6
@export var sprint_cost := 14.0

@export_group("Health")
@export var max_health := 100.0
@export var stagger_time := 0.45
@export var knockdown_time := 1.15

@export_group("Rally")
## Seconds the lost health stays fully recoverable before it starts draining away.
@export var rally_hold := 1.0
## How fast recoverable health drains away, per second.
@export var rally_drain := 12.0
## Health won back per point of damage dealt (times the weapon form's rally).
@export var rally_ratio := 0.4

@export_group("Flask")
@export var max_flasks := 4
@export var flask_heal := 45.0
@export var drink_time := 1.1
## When the heal lands, from the start of the drink.
@export var drink_heal_at := 0.53
@export var drink_move_speed := 1.0

@export_group("Weapons")
## Plain transform (not mid-combo): its length and when the weapon changes.
@export var transform_time := 0.5
@export var transform_swap_at := 0.27
@export var transform_move_speed := 2.0
## How long an early press is remembered.
@export var input_buffer := 0.3
@export var lock_range := 24.0
@export var critical_damage := 280.0
@export var critical_time := 1.3
@export var critical_hit_at := 0.43
## How close to an enemy's critical point you must be to trigger a critical hit.
@export var critical_reach := 2.4

var state := State.MOVE
var state_time := 0.0
var health: float
var rally := 0.0
var stamina: float
var flasks: int
var lock_target: Node3D = null
var weapon := &""
var form := &""
var form_index := 0

var _buffered := &""
var _buffer_left := 0.0
var _roll_held := -1.0
var _sprinting := false
var _sprint_spent := false
var _regen_wait := 0.0
var _rally_wait := 0.0
var _move_dir := Vector3.FORWARD
var _move := {}          # the attack being swung
var _combo := 0          # index into the form's light combo
var _charge := 0.0
var _charging_done := false
var _heavy_held := false
var _swapped := false
var _knockback := Vector3.ZERO
var _stagger_len := 0.0
var _stagger_anim := &"Hit"
var _last_hit_token := -1
var _healed := false
var _crit_target: Node3D
var _crit_dealt := false
var _anim_name := &""
var _meshes := {}
var _last_step_half := -1
var _swing_sounded := false
var trail: WeaponTrail
var whip_rope: WhipRope

@onready var model: Node3D = $Model
@onready var skeleton: Skeleton3D = $Model.find_children("*", "Skeleton3D", true, false)[0]
@onready var anim: AnimationPlayer = $Model.find_children("*", "AnimationPlayer", true, false)[0]
@onready var hurtbox: Hurtbox = $Hurtbox
var sword_hitbox: Hitbox
var _hitbox_shape: BoxShape3D


func _ready() -> void:
	health = max_health
	stamina = max_stamina
	flasks = max_flasks
	ModelUtil.use_vertex_colours(model)
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	for loop_name in [&"Idle", &"Run", &"TwoH_Idle", &"TwoH_Run", &"StrafeL", &"StrafeR", &"TwoH_StrafeL", &"TwoH_StrafeR"]:
		anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	_build_weapon_slot()
	equip(WeaponData.ORDER[clampi(Game.weapon_index, 0, WeaponData.ORDER.size() - 1)])
	_play(&"Idle")


## The weapon hangs on the knight's "sword" bone (its grip): every form's model sits
## there, and only the current one is shown. One hitbox is resized to fit each form.
func _build_weapon_slot() -> void:
	var attach := BoneAttachment3D.new()
	attach.name = "WeaponAttach"
	attach.bone_name = "sword"
	skeleton.add_child(attach)
	var models: Node = load("res://assets/weapons/weapons.glb").instantiate()
	for mi in models.find_children("*", "MeshInstance3D", true, false):
		mi.get_parent().remove_child(mi)
		mi.owner = null
		mi.transform = Transform3D.IDENTITY
		mi.visible = false
		attach.add_child(mi)
		_meshes[String(mi.name)] = mi
	models.free()
	ModelUtil.use_vertex_colours(attach)

	sword_hitbox = Hitbox.new()
	sword_hitbox.name = "WeaponHitbox"
	sword_hitbox.collision_layer = 0
	sword_hitbox.collision_mask = 16  # enemy_hurtbox
	sword_hitbox.source = self
	var cs := CollisionShape3D.new()
	_hitbox_shape = BoxShape3D.new()
	cs.shape = _hitbox_shape
	sword_hitbox.add_child(cs)
	attach.add_child(sword_hitbox)
	sword_hitbox.landed.connect(_on_hit_landed)

	trail = WeaponTrail.new()
	trail.name = "WeaponTrail"
	add_child(trail)
	whip_rope = WhipRope.new()
	whip_rope.name = "WhipRope"
	whip_rope.anchor = attach
	whip_rope.visible = false
	add_child(whip_rope)


## Pick up a weapon (from WeaponData.WEAPONS), in its normal form.
func equip(weapon_id: StringName) -> void:
	weapon = weapon_id
	_set_form(0)


func _set_form(index: int) -> void:
	var forms: Array = WeaponData.WEAPONS[weapon].forms
	form_index = index % forms.size()
	form = forms[form_index]
	var f: Dictionary = WeaponData.FORMS[form]
	for mesh_name in _meshes:
		_meshes[mesh_name].visible = mesh_name == f.mesh
	var hb: Array = f.hitbox
	_hitbox_shape.size = Vector3(hb[2], hb[1], hb[2])
	sword_hitbox.position = Vector3(0, hb[0], 0)  # the grip bone runs along the weapon
	whip_rope.visible = form == &"whip"
	whip_rope._points.clear()  # straighten it next frame
	_combo = 0
	weapon_changed.emit(weapon, form)


func form_data() -> Dictionary:
	return WeaponData.FORMS[form]


func _physics_process(delta: float) -> void:
	state_time += delta
	_buffer_left -= delta
	if _buffer_left <= 0.0:
		_buffered = &""
	_read_buttons(delta)
	_tick_stamina(delta)
	_tick_rally(delta)
	_validate_lock()

	match state:
		State.MOVE:
			_state_move(delta)
		State.ROLL:
			_state_roll(delta)
		State.BACKSTEP:
			_state_backstep(delta)
		State.QUICKSTEP:
			_state_quickstep(delta)
		State.ATTACK:
			_state_attack(delta)
		State.TRANSFORM:
			_state_transform(delta)
		State.DRINK:
			_state_drink(delta)
		State.CRITICAL:
			_state_critical(delta)
		State.STAGGER:
			_state_stagger(delta)
		State.DEAD:
			_state_dead(delta)

	if is_on_floor():
		velocity.y = maxf(velocity.y, -1.0)
	else:
		velocity.y -= gravity * delta
	move_and_slide()

	# the trail follows the blade's edge while it can hit (the whip's cord shows its own motion)
	trail.emitting = sword_hitbox.active and form != &"whip"
	if trail.emitting:
		var half := _hitbox_shape.size.y * 0.5
		var t := sword_hitbox.global_transform
		trail.add_sample(t * Vector3(0, -half, 0), t * Vector3(0, half, 0))


# ------------------------------------------------------------------ input

func _read_buttons(delta: float) -> void:
	if state == State.DEAD or not input_enabled:
		_heavy_held = false
		return
	var shift := Input.is_physical_key_pressed(KEY_SHIFT)
	if Input.is_action_just_pressed("attack"):
		request(&"heavy" if shift else &"attack")
	if Input.is_action_just_pressed("heavy_attack"):
		request(&"heavy")
	_heavy_held = Input.is_action_pressed("heavy_attack") or (shift and Input.is_action_pressed("attack"))
	if Input.is_action_just_pressed("transform"):
		request(&"transform")
	if Input.is_action_just_pressed("use_item"):
		request(&"drink")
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


## Queue an action (roll, attack, heavy, transform, drink); it fires as soon as the
## current state allows.
func request(action: StringName) -> void:
	_buffered = action
	_buffer_left = input_buffer


func _move_input() -> Vector3:
	if not input_enabled:
		return Vector3.ZERO
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if v == Vector2.ZERO:
		return Vector3.ZERO
	var basis := camera_rig.yaw_basis() if camera_rig else Basis()
	var dir := basis * Vector3(v.x, 0.0, v.y)
	dir.y = 0.0
	return dir.normalized() * minf(v.length(), 1.0)


## Start a buffered action if this state allows it. Returns true if one started.
## in_combo: true during an attack's recovery, where light presses continue the combo
## and transform becomes a transform attack.
func _try_actions(allow_roll: bool, allow_attack: bool, in_combo := false) -> bool:
	match _buffered:
		&"roll":
			if allow_roll and stamina > 0.0:
				_buffered = &""
				_dodge()
				return true
		&"attack":
			if allow_attack and stamina > 0.0:
				_buffered = &""
				var target := _find_crit_target()
				if target:
					_start_critical(target)
				else:
					var light: Array = form_data().light
					if not in_combo:
						_combo = 0
					_start_attack(light[_combo % light.size()])
					_combo += 1
				return true
		&"heavy":
			if allow_attack and stamina > 0.0:
				_buffered = &""
				_combo = 0
				_start_attack(form_data().heavy)
				return true
		&"transform":
			if in_combo and allow_attack and stamina > 0.0:
				# transform attack: switch form and swing in one motion
				_buffered = &""
				_set_form(form_index + 1)
				Sfx.play(&"transform", self)
				_start_attack(form_data().transform_attack)
				return true
			if not in_combo and allow_attack:
				_buffered = &""
				_start_transform()
				return true
		&"drink":
			if not in_combo and flasks > 0:
				_buffered = &""
				_start_drink()
				return true
	return false


# ------------------------------------------------------------------ stamina and rally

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
	elif state in [State.ROLL, State.BACKSTEP, State.QUICKSTEP, State.ATTACK, State.CRITICAL]:
		pass
	else:
		_regen_wait -= delta
		if _regen_wait <= 0.0:
			stamina = minf(stamina + stamina_regen * delta, max_stamina)
	if stamina != before:
		stamina_changed.emit(stamina, max_stamina)


func _tick_rally(delta: float) -> void:
	if rally <= 0.0:
		return
	_rally_wait -= delta
	if _rally_wait <= 0.0:
		rally = maxf(rally - rally_drain * delta, 0.0)
		rally_changed.emit(rally)


## Win back recently lost health: `dealt` is damage just done to an enemy.
func _rally_from(dealt: float, multiplier: float) -> void:
	if rally <= 0.0 or state == State.DEAD:
		return
	var regained := minf(rally, dealt * rally_ratio * multiplier)
	health = minf(health + regained, max_health)
	rally -= regained
	if regained > 0.5:
		Sfx.play(&"rally", null, -12.0)
	health_changed.emit(health, max_health)
	rally_changed.emit(rally)


func _on_hit_landed(hurt: Hurtbox) -> void:
	var dealt := sword_hitbox.damage * hurt.damage_multiplier
	_rally_from(dealt, form_data().rally)
	Sfx.play(&"hit_stone_heavy" if dealt >= 80.0 else &"hit_stone", hurt)
	var at := _contact_point(hurt)
	Fx.burst(get_tree().current_scene, at, &"stone", (global_position - at).normalized() + Vector3.UP)


## Where the weapon meets a hurtbox: the closest point on the blade to the hurtbox's
## centre, pulled onto its surface.
func _contact_point(hurt: Hurtbox) -> Vector3:
	var t := sword_hitbox.global_transform
	var half := _hitbox_shape.size.y * 0.5
	var a := t * Vector3(0, -half, 0)
	var ab := t * Vector3(0, half, 0) - a
	var c := hurt.global_position
	var p := a + ab * clampf((c - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	var r := 0.4
	for child in hurt.get_children():
		if child is CollisionShape3D and (child.shape is SphereShape3D or child.shape is CapsuleShape3D):
			r = child.shape.radius
	var d := p - c
	return c + d.normalized() * minf(r, d.length()) if d.length() > 0.001 else c


# ------------------------------------------------------------------ states

func _enter(next: State) -> void:
	state = next
	state_time = 0.0


func _state_move(delta: float) -> void:
	if _try_actions(true, true):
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

	_locomotion(hv, sprint)


## Idle, run, or, while locked on, strafe and walk backwards (the run cycle reversed);
## with a footstep on each half of the cycle.
func _locomotion(hv: Vector3, sprint: bool) -> void:
	var prefix := "TwoH_" if form_data().two_handed else ""
	var speed := hv.length()
	if speed <= 0.4:
		_play(StringName(prefix + "Idle"))
		_last_step_half = -1
		return
	var local := model.global_basis.inverse() * hv
	var fwd := -local.z
	var side := local.x
	if lock_target and not sprint and absf(side) > absf(fwd) * 1.1:
		_play(StringName(prefix + ("StrafeR" if side > 0.0 else "StrafeL")))
		anim.speed_scale = clampf(speed / 1.6, 0.6, 2.4)
	elif lock_target and not sprint and fwd < 0.0:
		_play(StringName(prefix + "Run"), true)
		anim.speed_scale = clampf(speed / run_speed, 0.5, 1.6)
	else:
		_play(StringName(prefix + "Run"))
		anim.speed_scale = clampf(speed / run_speed, 0.5, 1.6)
	var length := anim.current_animation_length
	if length > 0.0:
		var half := int(anim.current_animation_position / length * 2.0) % 2
		if _last_step_half != -1 and half != _last_step_half:
			Sfx.play(&"footstep", self, -4.0 if sprint else -9.0, 0.1)
		_last_step_half = half


## Bloodborne's dodge: locked on, quickstep (unless heading straight at the target, which
## rolls); not locked on, roll. With no stick input: a backward quickstep when locked on,
## the backstep otherwise.
func _dodge() -> void:
	var input := _move_input()
	var locked := lock_target != null and quickstep_when_locked
	if input.length() <= 0.1:
		if locked:
			_start_quickstep(-_facing())
		else:
			_start_backstep()
		return
	if locked:
		var to: Vector3 = lock_target.get_lock_point() - global_position
		to.y = 0.0
		if to.length() < 0.01 or input.angle_to(to.normalized()) > deg_to_rad(quickstep_forward_cone_deg):
			_start_quickstep(input)
			return
	_start_roll()


func _start_quickstep(dir: Vector3) -> void:
	_spend(quickstep_cost)
	_move_dir = dir.normalized()
	sword_hitbox.active = false
	# keep facing the target; pick the animation from the dash direction relative to it
	var local := model.global_basis.inverse() * _move_dir
	var which := "B" if local.z > absf(local.x) else ("R" if local.x > 0.0 else "L")
	var prefix := "TwoH_" if form_data().two_handed else ""
	_anim_name = &""
	_enter(State.QUICKSTEP)
	_play(StringName(prefix + "Quickstep" + which))
	Sfx.play(&"quickstep", self, -2.0)
	Fx.burst(get_tree().current_scene, global_position + Vector3.UP * 0.6, &"mist")


func _state_quickstep(delta: float) -> void:
	_travel(_move_dir, quickstep_distance, quickstep_move_time)
	if lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, delta)
	_sync(_anim_name, [quickstep_time], [0.467])
	# the haze it leaves along the way
	if state_time - get_physics_process_delta_time() < 0.1 and state_time >= 0.1:
		Fx.burst(get_tree().current_scene, global_position + Vector3.UP * 0.6, &"mist")
	if state_time >= quickstep_cancel_from and _try_actions(true, true):
		return
	if state_time >= quickstep_time:
		_enter(State.MOVE)


func _start_roll() -> void:
	_spend(roll_cost)
	Sfx.play(&"roll", self, -3.0)
	_move_dir = _move_input().normalized()
	model.rotation.y = atan2(-_move_dir.x, -_move_dir.z)
	sword_hitbox.active = false
	_enter(State.ROLL)
	_play(&"Roll")


func _state_roll(_delta: float) -> void:
	_travel(_move_dir, roll_distance, roll_move_time)
	_sync(&"Roll", [roll_move_time, roll_time], [0.4, 0.567])
	if state_time >= roll_cancel_from and _try_actions(true, true):
		return
	if state_time >= roll_time:
		_enter(State.MOVE)


func _start_backstep() -> void:
	_spend(backstep_cost)
	Sfx.play(&"roll", self, -7.0)
	_move_dir = -_facing()
	sword_hitbox.active = false
	_enter(State.BACKSTEP)
	_play(&"Backstep")


func _state_backstep(_delta: float) -> void:
	_travel(_move_dir, backstep_distance, backstep_move_time)
	_sync(&"Backstep", [backstep_time], [0.367])
	if state_time >= backstep_cancel_from and _try_actions(true, true):
		return
	if state_time >= backstep_time:
		_enter(State.MOVE)


## Fast out of the gate, easing to a stop: speed ∝ (1 - u²), scaled to cover `distance`.
func _travel(dir: Vector3, distance: float, move_time: float) -> void:
	var speed := 0.0
	if state_time < move_time:
		var u := state_time / move_time
		speed = distance / move_time * 1.5 * (1.0 - u * u)
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed


func _start_attack(m: Dictionary) -> void:
	_spend(m.cost)
	_move = m
	_swing_sounded = false
	_charge = 0.0
	_charging_done = m.charge <= 0.0
	sword_hitbox.damage = m.damage
	sword_hitbox.poise_damage = m.poise
	sword_hitbox.stagger = 1
	sword_hitbox.knockback = 1.0
	sword_hitbox.token = Time.get_ticks_usec()
	if lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, 1.0, true)
	else:
		var input := _move_input()
		if input.length() > 0.1:
			_face_toward(input, 1.0, true)
	_anim_name = &""  # restart even if the last swing used the same animation
	_enter(State.ATTACK)
	_play(m.anim)


func _state_attack(delta: float) -> void:
	var m := _move
	var windup: float = m.windup
	var charging := false
	# heavies hold at the top of the windup while the button stays down
	if not _charging_done and state_time - _charge >= windup:
		if _heavy_held and _charge < m.charge:
			_charge = minf(_charge + delta, m.charge)
			charging = true
		else:
			_charging_done = true
			var bonus: float = 0.5 * (_charge / m.charge)
			sword_hitbox.damage = m.damage * (1.0 + bonus)
			sword_hitbox.poise_damage = m.poise * (1.0 + bonus)
	var t := state_time - _charge
	var active_to: float = windup + m.active
	var total: float = active_to + m.recovery

	var lunge := 0.0
	if t < active_to and not charging:
		lunge = m.lunge * (1.0 - t / active_to)
	var fwd := _facing()
	velocity.x = fwd.x * lunge
	velocity.z = fwd.z * lunge
	if (t < windup or charging) and lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, delta * 0.5)

	sword_hitbox.active = not charging and t >= windup and t < active_to
	if not _swing_sounded and not charging and t >= windup - 0.05:
		_swing_sounded = true
		var heavy: bool = m.cost >= 20.0 or form_data().two_handed
		Sfx.play(&"swing_whip" if form == &"whip" else (&"swing_heavy" if heavy else &"swing_light"), self, -2.0)
	if charging:
		anim.speed_scale = 0.0
	else:
		_sync(m.anim, [windup, active_to, total], WeaponData.ANIM_MARKS[m.anim], t)

	# after the swing: keep the combo going, transform-attack, or roll out once the blade has passed
	if t >= active_to and _try_actions(t >= active_to + 0.08, true, true):
		return
	if t >= total:
		sword_hitbox.active = false
		_enter(State.MOVE)


func _start_transform() -> void:
	_swapped = false
	sword_hitbox.active = false
	_anim_name = &""
	_enter(State.TRANSFORM)
	_play(&"Transform")


func _state_transform(delta: float) -> void:
	var input := _move_input()
	var hv := Vector3(velocity.x, 0.0, velocity.z).move_toward(input * transform_move_speed, acceleration * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, delta)
	_sync(&"Transform", [transform_swap_at, transform_time], [0.267, 0.5])
	if not _swapped and state_time >= transform_swap_at:
		_swapped = true
		_set_form(form_index + 1)
		Sfx.play(&"transform", self)
	if state_time >= transform_time:
		_enter(State.MOVE)


func _start_drink() -> void:
	flasks -= 1
	flasks_changed.emit(flasks)
	Sfx.play(&"drink", self, -3.0)
	_healed = false
	_enter(State.DRINK)
	_play(&"Drink")


func _state_drink(delta: float) -> void:
	var input := _move_input()
	var hv := Vector3(velocity.x, 0.0, velocity.z).move_toward(input * drink_move_speed, acceleration * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, delta)
	_sync(&"Drink", [drink_heal_at, drink_time], [0.533, 1.1])
	if not _healed and state_time >= drink_heal_at:
		_healed = true
		Sfx.play(&"heal", null, -9.0)
		health = minf(health + flask_heal, max_health)
		rally = minf(rally, max_health - health)
		health_changed.emit(health, max_health)
		rally_changed.emit(rally)
	if state_time >= drink_time:
		_enter(State.MOVE)


## An enemy whose poise is broken, close enough to its critical point.
func _find_crit_target() -> Node3D:
	for n in get_tree().get_nodes_in_group("enemy"):
		if not n.has_method("crit_open") or not n.crit_open():
			continue
		var point: Vector3 = n.get_crit_point()
		if global_position.distance_to(point) <= critical_reach:
			return n
	return null


func _start_critical(target: Node3D) -> void:
	_crit_target = target
	_crit_dealt = false
	sword_hitbox.active = false
	target.begin_critical()
	_enter(State.CRITICAL)
	_play(&"Critical")


func _state_critical(delta: float) -> void:
	# glide onto the critical point over the first 0.2 s, facing the target
	var point: Vector3 = _crit_target.get_crit_point()
	var to := point - global_position
	to.y = 0.0
	var v := to / maxf(0.2 - state_time, delta) if state_time < 0.2 else Vector3.ZERO
	velocity.x = v.x
	velocity.z = v.z
	_face_toward(_crit_target.global_position - global_position, 1.0, true)
	_sync(&"Critical", [critical_hit_at, critical_time], [0.433, 1.3])
	if not _crit_dealt and state_time >= critical_hit_at:
		_crit_dealt = true
		_crit_target.receive_critical(critical_damage)
		_rally_from(critical_damage, 1.0)
		Sfx.play(&"critical", self, 2.0)
		Fx.burst(get_tree().current_scene, _crit_target.get_lock_point(), &"crit", global_position - _crit_target.global_position + Vector3.UP)
		Game.hit_stop(0.12)
		Game.shake(0.5)
	if state_time >= critical_time:
		_crit_target.end_critical()
		_enter(State.MOVE)


func _state_stagger(_delta: float) -> void:
	var fade := maxf(0.0, 1.0 - state_time / (_stagger_len * 0.6))
	velocity.x = _knockback.x * fade
	velocity.z = _knockback.z * fade
	var length := anim.get_animation(_stagger_anim).length
	_sync(_stagger_anim, [_stagger_len], [length])
	if state_time >= _stagger_len:
		_enter(State.MOVE)


func _state_dead(delta: float) -> void:
	velocity.x = lerpf(velocity.x, 0.0, 1.0 - exp(-6.0 * delta))
	velocity.z = lerpf(velocity.z, 0.0, 1.0 - exp(-6.0 * delta))
	anim.speed_scale = 1.0


# ------------------------------------------------------------------ animation

func _play(anim_name: StringName, backwards := false) -> void:
	var key := StringName(String(anim_name) + ("<" if backwards else ""))
	if _anim_name == key:
		return
	_anim_name = key
	anim.speed_scale = 1.0
	if backwards:
		anim.play_backwards(anim_name, BLEND)
	else:
		anim.play(anim_name, BLEND)


## Keep `anim_name` in step with the state: state_marks are times in the state, anim_marks
## the matching animation times. Sets the playback rate for the current stretch and
## corrects any drift.
func _sync(anim_name: StringName, state_marks: Array, anim_marks: Array, t := -1.0) -> void:
	if t < 0.0:
		t = state_time
	_play(anim_name)
	var s0 := 0.0
	var a0 := 0.0
	var target: float = anim_marks[-1]
	var rate := 1.0
	for i in state_marks.size():
		var s1: float = state_marks[i]
		var a1: float = anim_marks[i]
		if t <= s1:
			rate = (a1 - a0) / maxf(s1 - s0, 0.001)
			target = a0 + (t - s0) * rate
			break
		s0 = s1
		a0 = a1
	anim.speed_scale = rate
	if anim.is_playing() and absf(anim.current_animation_position - target) > 0.05:
		anim.seek(target, true)


# ------------------------------------------------------------------ getting hit

func is_invulnerable() -> bool:
	match state:
		State.ROLL:
			return state_time >= iframes_from and state_time < iframes_to
		State.BACKSTEP:
			return state_time >= 0.02 and state_time < backstep_iframes_to
		State.QUICKSTEP:
			return state_time >= quickstep_iframes_from and state_time < quickstep_iframes_to
		State.STAGGER:
			return _stagger_len >= knockdown_time and state_time > 0.15  # no hits while knocked down
		State.CRITICAL, State.DEAD:
			return true
	return false


## Called by a Hurtbox. Returns false when the hit doesn't count (i-frames, same attack).
func take_hit(hitbox: Hitbox, hurt: Hurtbox) -> bool:
	if is_invulnerable():
		return false
	if hitbox.token != 0 and hitbox.token == _last_hit_token:
		return false
	_last_hit_token = hitbox.token
	var damage := minf(hitbox.damage * hurt.damage_multiplier, health)
	var away := global_position - hitbox.global_position
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else -_facing()

	health -= damage
	# rally: the chunk just lost can be won back; whatever was left of the last one is gone
	rally = damage
	_rally_wait = rally_hold
	health_changed.emit(health, max_health)
	rally_changed.emit(rally)
	_knockback = away * hitbox.knockback
	sword_hitbox.active = false
	model.rotation.y = atan2(away.x, away.z)  # turn to face the blow
	Sfx.play(&"player_hurt", self)
	if hitbox.stagger >= 2:
		Sfx.play(&"knockdown", self, -2.0)
	Fx.burst(get_tree().current_scene, global_position + Vector3(0, 1.2, 0) - away * 0.2, &"blood", away + Vector3.UP)
	Game.hit_stop(0.08)
	Game.shake(0.45 if hitbox.stagger >= 2 else 0.25)

	if health <= 0.0:
		_die()
	elif hitbox.stagger >= 2:
		_stagger(knockdown_time, &"Knockdown")
	elif hitbox.stagger >= 1:
		_stagger(stagger_time, &"Hit")
	return true


func _stagger(duration: float, anim_name: StringName) -> void:
	_stagger_len = duration
	_stagger_anim = anim_name
	_anim_name = &""  # replay even if it's the same reaction
	_enter(State.STAGGER)


func _die() -> void:
	if state == State.DEAD:
		return
	rally = 0.0
	rally_changed.emit(rally)
	_set_lock(null)
	sword_hitbox.active = false
	_enter(State.DEAD)
	_play(&"Death")
	died.emit()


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
