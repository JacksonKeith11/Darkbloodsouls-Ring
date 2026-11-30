class_name Golem
extends CharacterBody3D
## The Mossbound Colossus.
##
## Walks toward the player and picks an attack by distance. While winding up it turns
## to follow you; at the commit frame it stops, so a late roll to the side works.
## Hitboxes ride the bones (fists, forearm) and switch on for each attack's active
## frames; hurtboxes cover the torso, head, arms and legs.
##
## Frame numbers are at 30 fps, matching the Blender actions in assets/golem/source.

signal health_changed(value: float, max_value: float)
signal poise_broken
signal awakened
signal died

enum State { DORMANT, CHASE, ATTACK, RECOVER, STAGGERED, DEAD }

const FPS := 30.0

@export var player: Player
@export var max_health := 1300.0
@export var walk_speed := 2.1
## Radians per second while walking.
@export var turn_rate := 1.9
@export var aggro_range := 18.0
@export var gravity := 24.0
## Off: the golem stands still unless told to attack (used by the tests).
@export var ai_enabled := true

@export_group("Poise")
## Hidden meter; each hit takes its hitbox's poise_damage. At zero the golem kneels.
@export var max_poise := 120.0
## Seconds without being hit before poise starts refilling, and how fast it refills.
@export var poise_regen_delay := 5.0
@export var poise_regen := 20.0
## Frames of the Stagger animation (30 fps) when a critical hit can be landed.
@export var crit_window := Vector2(16, 100)
## Where the player stands for the critical hit: this far in front of the golem.
@export var crit_distance := 2.1

## range: distances it starts the attack from. track_until: the frame it stops turning
## toward you. windows: frames each hitbox is live. impact: frame for shake and dust.
var attacks := {
	&"Slam": {
		"range": Vector2(0.0, 5.2), "track_until": 30, "track_rate": 2.4, "weight": 1.0,
		"windows": {&"fist_l": Vector2(44, 50), &"fist_r": Vector2(44, 50), &"shockwave": Vector2(46, 50)},
		"impact": 46, "whoosh": 41,
	},
	&"Sweep": {
		"range": Vector2(0.0, 4.2), "track_until": 26, "track_rate": 2.6, "weight": 1.0,
		"windows": {&"hand_r": Vector2(33, 44), &"forearm_r": Vector2(33, 44)},
		"impact": -1, "whoosh": 33,
	},
}

## bone "" = attached to the golem itself (offset in its local space, forward is -Z).
var hitbox_defs := {
	&"fist_l": {"bone": "hand.L", "offset": Vector3(0, 0.25, 0), "radius": 0.6, "damage": 42.0, "stagger": 2, "knockback": 7.0},
	&"fist_r": {"bone": "hand.R", "offset": Vector3(0, 0.25, 0), "radius": 0.6, "damage": 42.0, "stagger": 2, "knockback": 7.0},
	&"shockwave": {"bone": "", "offset": Vector3(0, 0.4, -2.6), "radius": 2.0, "damage": 24.0, "stagger": 1, "knockback": 6.0},
	&"hand_r": {"bone": "hand.R", "offset": Vector3(0, 0.25, 0), "radius": 0.7, "damage": 34.0, "stagger": 1, "knockback": 8.0},
	&"forearm_r": {"bone": "forearm.R", "offset": Vector3(0, 0.45, 0), "radius": 0.55, "damage": 34.0, "stagger": 1, "knockback": 8.0},
}

## Sphere when "height" is 0, capsule otherwise (along the bone).
var hurtbox_defs := [
	{"bone": "chest", "offset": Vector3(0, 0.15, 0), "radius": 0.95, "height": 2.2},
	{"bone": "hips", "offset": Vector3(0, 0.1, 0), "radius": 0.75, "height": 0.0},
	{"bone": "head", "offset": Vector3(0, 0.2, 0), "radius": 0.42, "height": 0.0, "mult": 1.25},
	{"bone": "forearm.L", "offset": Vector3(0, 0.45, 0), "radius": 0.42, "height": 1.2},
	{"bone": "forearm.R", "offset": Vector3(0, 0.45, 0), "radius": 0.42, "height": 1.2},
	{"bone": "hand.L", "offset": Vector3(0, 0.25, 0), "radius": 0.45, "height": 0.0},
	{"bone": "hand.R", "offset": Vector3(0, 0.25, 0), "radius": 0.45, "height": 0.0},
	{"bone": "shin.L", "offset": Vector3(0, 0.25, 0), "radius": 0.42, "height": 0.0},
	{"bone": "shin.R", "offset": Vector3(0, 0.25, 0), "radius": 0.42, "height": 0.0},
]

var state := State.DORMANT
var state_time := 0.0
var health: float
var poise: float
var hitboxes := {}
var hurtboxes: Array[Hurtbox] = []

var _current := &""
var _attack_token := 0
var _impact_done := false
var _whooshed := false
var _last_step_half := -1
var _recover_for := 1.0
var _last_attack := &""
var _repeats := 0
var _last_hit_token := -1
var _lock_marker: Marker3D
var _flash_mat: StandardMaterial3D
var _flash_tween: Tween
var _poise_wait := 0.0
var _crit_taken := false
var _in_critical := false

@onready var model: Node3D = $Model
@onready var skeleton: Skeleton3D = $Model.find_children("*", "Skeleton3D", true, false)[0]
@onready var anim: AnimationPlayer = $Model.find_children("*", "AnimationPlayer", true, false)[0]
@onready var mesh: MeshInstance3D = $Model.find_children("*", "MeshInstance3D", true, false)[0]


func _ready() -> void:
	health = max_health
	poise = max_poise
	for loop_name in [&"Idle", &"Walk"]:
		anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	anim.play(&"Idle")
	ModelUtil.use_vertex_colours(model)
	_build_boxes()
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.albedo_color = Color(1, 0.95, 0.85, 0.0)
	mesh.material_overlay = _flash_mat


func _build_boxes() -> void:
	var attachments := {}
	var attach := func(bone: String) -> Node3D:
		if bone == "":
			return self
		if not attachments.has(bone):
			var ba := BoneAttachment3D.new()
			ba.name = "Attach_" + bone.replace(".", "_")
			ba.bone_name = bone
			skeleton.add_child(ba)
			attachments[bone] = ba
		return attachments[bone]

	for key in hitbox_defs:
		var d: Dictionary = hitbox_defs[key]
		var hb := Hitbox.new()
		hb.name = "Hit_" + String(key)
		hb.collision_layer = 0
		hb.collision_mask = 8  # player_hurtbox
		hb.damage = d.damage
		hb.stagger = d.stagger
		hb.knockback = d.knockback
		hb.source = self
		hb.position = d.offset
		hb.add_child(_shape(d.radius, 0.0))
		attach.call(d.bone).add_child(hb)
		hitboxes[key] = hb

	for d in hurtbox_defs:
		var hu := Hurtbox.new()
		hu.name = "Hurt_" + String(d.bone).replace(".", "_")
		hu.collision_layer = 16  # enemy_hurtbox
		hu.collision_mask = 0
		hu.damage_multiplier = d.get("mult", 1.0)
		hu.position = d.offset
		hu.add_child(_shape(d.radius, d.height))
		attach.call(d.bone).add_child(hu)
		hurtboxes.append(hu)

	_lock_marker = Marker3D.new()
	_lock_marker.name = "LockPoint"
	_lock_marker.position = Vector3(0, 0.35, 0)
	attach.call("chest").add_child(_lock_marker)


func _shape(radius: float, height: float) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	if height > 0.0:
		var c := CapsuleShape3D.new()
		c.radius = radius
		c.height = maxf(height, radius * 2.0)
		cs.shape = c
	else:
		var s := SphereShape3D.new()
		s.radius = radius
		cs.shape = s
	return cs


# ------------------------------------------------------------------ AI

func _physics_process(delta: float) -> void:
	state_time += delta
	match state:
		State.DORMANT:
			_stop()
			if ai_enabled and player and _to_player().length() < aggro_range:
				_awaken()
		State.CHASE:
			_chase(delta)
		State.ATTACK:
			_attack(delta)
		State.STAGGERED:
			_stop()
			if not _in_critical and (anim.current_animation != &"Stagger"):
				_recover_for = 0.4
				_enter(State.RECOVER)
		State.RECOVER:
			_stop()
			_turn_toward(_to_player(), turn_rate * 0.6, delta)
			if state_time >= _recover_for:
				_enter(State.CHASE)
		State.DEAD:
			_stop()
	if state != State.STAGGERED and state != State.DEAD:
		_poise_wait -= delta
		if _poise_wait <= 0.0:
			poise = minf(poise + poise_regen * delta, max_poise)
	if not is_on_floor():
		velocity.y -= gravity * delta
	move_and_slide()


func _enter(next: State) -> void:
	state = next
	state_time = 0.0


func _awaken() -> void:
	Sfx.play(&"golem_roar", self, 2.0, 0.03)
	_enter(State.CHASE)
	awakened.emit()


func _chase(delta: float) -> void:
	if not ai_enabled or player == null or not player.is_alive():
		_stop()
		_play(&"Idle")
		return
	var to := _to_player()
	var dist := to.length()
	_turn_toward(to, turn_rate, delta)
	var angle := _angle_to(to)
	var pick := _choose_attack(dist, angle)
	if pick != &"":
		start_attack(pick)
		return
	if dist > 2.6 and angle < deg_to_rad(70.0):
		var fwd := _forward()
		var pace := walk_speed * clampf(1.0 - angle / deg_to_rad(70.0), 0.3, 1.0)
		velocity.x = fwd.x * pace
		velocity.z = fwd.z * pace
		_play(&"Walk")
		_footsteps()
	else:
		_stop()
		_play(&"Walk" if angle > 0.35 else &"Idle")


func _choose_attack(dist: float, angle: float) -> StringName:
	if angle > deg_to_rad(40.0):
		return &""
	var options: Array[StringName] = []
	var weights: Array[float] = []
	var total := 0.0
	for key in attacks:
		var a: Dictionary = attacks[key]
		if dist < a.range.x or dist > a.range.y:
			continue
		var w: float = a.weight
		if key == _last_attack and _repeats >= 1:
			w *= 0.25  # rarely the same move three times running
		options.append(key)
		weights.append(w)
		total += w
	if options.is_empty():
		return &""
	var roll := randf() * total
	for i in options.size():
		roll -= weights[i]
		if roll <= 0.0:
			return options[i]
	return options[-1]


## Start an attack now (also used by the tests).
func start_attack(attack_name: StringName) -> void:
	_repeats = _repeats + 1 if attack_name == _last_attack else 0
	_last_attack = attack_name
	_current = attack_name
	_attack_token += 1
	for hb in hitboxes.values():
		hb.token = _attack_token
		hb.active = false
	_impact_done = false
	_whooshed = false
	Sfx.play(&"golem_grind", self, -3.0)
	anim.play(attack_name, 0.15)
	anim.seek(0.0, true)
	_stop()
	_enter(State.ATTACK)


func _attack(delta: float) -> void:
	_stop()
	var a: Dictionary = attacks[_current]
	var frame := anim.current_animation_position * FPS
	if frame < a.track_until and player:
		_turn_toward(_to_player(), a.track_rate, delta)
	for key in hitboxes:
		var w: Vector2 = a.windows.get(key, Vector2(-1, -1))
		hitboxes[key].active = frame >= w.x and frame < w.y
	if not _whooshed and frame >= a.whoosh:
		_whooshed = true
		Sfx.play(&"golem_sweep", self, 0.0, 0.05)
	if a.impact >= 0 and not _impact_done and frame >= a.impact:
		_impact_done = true
		_on_impact()
	var length := anim.get_animation(_current).length * FPS
	if anim.current_animation != _current or frame >= length - 0.5:
		for hb in hitboxes.values():
			hb.active = false
		_recover_for = randf_range(0.6, 1.3)
		_play(&"Idle")
		_enter(State.RECOVER)


func _on_impact() -> void:
	var at: Vector3 = hitboxes[&"shockwave"].global_position
	at.y = 0.05
	var dist := player.global_position.distance_to(at) if player else 10.0
	Game.shake(clampf(0.9 - dist * 0.07, 0.15, 0.9))
	Sfx.play(&"slam_impact", at, 3.0, 0.03)
	_dust(at)


func _dust(at: Vector3) -> void:
	var p := CPUParticles3D.new()
	var m := BoxMesh.new()
	m.size = Vector3.ONE * 0.12
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.33, 0.29)
	m.material = mat
	p.mesh = m
	p.amount = 60
	p.one_shot = true
	p.explosiveness = 0.95
	p.lifetime = 1.1
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 1.4
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 6.0
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.6
	get_parent().add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(2.0).timeout.connect(p.queue_free)


# ------------------------------------------------------------------ getting hit

## Called by a Hurtbox. Bosses don't flinch; they flash and take the damage.
func take_hit(hitbox: Hitbox, hurt: Hurtbox) -> bool:
	if state == State.DEAD:
		return false
	if hitbox.token != 0 and hitbox.token == _last_hit_token:
		return false
	_last_hit_token = hitbox.token
	health = maxf(health - hitbox.damage * hurt.damage_multiplier, 0.0)
	health_changed.emit(health, max_health)
	_flash()
	Game.hit_stop(0.05)
	Game.shake(0.12)
	if state == State.DORMANT:
		_awaken()
	if health <= 0.0:
		_die()
		return true
	if state != State.STAGGERED:
		poise -= hitbox.poise_damage * hurt.damage_multiplier
		_poise_wait = poise_regen_delay
		if poise <= 0.0:
			_break_poise()
	return true


## Poise gone: drops to one knee, core exposed, open to a critical hit.
func _break_poise() -> void:
	for hb in hitboxes.values():
		hb.active = false
	poise = max_poise
	_crit_taken = false
	_in_critical = false
	anim.play(&"Stagger", 0.1)
	anim.seek(0.0, true)
	Sfx.play(&"poise_break", self, 2.0)
	_enter(State.STAGGERED)
	Game.shake(0.5)
	poise_broken.emit()


## True while kneeling and a critical hit can still land.
func crit_open() -> bool:
	if state != State.STAGGERED or _crit_taken:
		return false
	var frame := anim.current_animation_position * FPS
	return frame >= crit_window.x and frame <= crit_window.y


func get_crit_point() -> Vector3:
	return global_position + _forward() * crit_distance


## The player has started a critical hit: hold the kneel until it's over.
func begin_critical() -> void:
	_crit_taken = true
	_in_critical = true
	anim.pause()


func receive_critical(damage: float) -> void:
	if state == State.DEAD:
		return
	health = maxf(health - damage, 0.0)
	health_changed.emit(health, max_health)
	_flash()
	if health <= 0.0:
		_die()


## The critical hit is finished: get up.
func end_critical() -> void:
	_in_critical = false
	if state == State.STAGGERED:
		anim.play(&"Stagger")
		anim.seek(maxf(anim.current_animation_position, crit_window.y / FPS), true)


func _flash() -> void:
	if _flash_tween:
		_flash_tween.kill()
	_flash_mat.albedo_color.a = 0.55
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_mat, "albedo_color:a", 0.0, 0.15)


func _die() -> void:
	_enter(State.DEAD)
	for hb in hitboxes.values():
		hb.active = false
	for hu in hurtboxes:
		hu.set_deferred("monitorable", false)
	remove_from_group("lock_target")
	Sfx.play(&"golem_death", self, 3.0, 0.0)
	anim.pause()
	var t := create_tween().set_parallel()
	t.tween_property(model, "rotation:x", deg_to_rad(-22.0), 2.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(model, "position:y", -1.6, 3.0).set_delay(0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	Game.shake(0.6)
	died.emit()


# ------------------------------------------------------------------ helpers

func is_alive() -> bool:
	return state != State.DEAD


func get_lock_point() -> Vector3:
	return _lock_marker.global_position


func _to_player() -> Vector3:
	if player == null:
		return Vector3.ZERO
	var v := player.global_position - global_position
	v.y = 0.0
	return v


func _forward() -> Vector3:
	var f := -global_basis.z
	f.y = 0.0
	return f.normalized()


func _angle_to(to: Vector3) -> float:
	if to.length() < 0.01:
		return 0.0
	return _forward().angle_to(to.normalized())


func _turn_toward(to: Vector3, rate: float, delta: float) -> void:
	if to.length() < 0.01:
		return
	rotation.y = rotate_toward(rotation.y, atan2(-to.x, -to.z), rate * delta)


func _stop() -> void:
	velocity.x = 0.0
	velocity.z = 0.0


## A heavy footfall on each half of the walk cycle.
func _footsteps() -> void:
	var length := anim.current_animation_length
	if length <= 0.0:
		return
	var half := int(anim.current_animation_position / length * 2.0) % 2
	if _last_step_half != -1 and half != _last_step_half:
		Sfx.play(&"golem_step", self, -2.0, 0.08)
		Game.shake(0.06)
	_last_step_half = half


func _play(anim_name: StringName) -> void:
	if anim.current_animation != anim_name:
		anim.play(anim_name, 0.25)
