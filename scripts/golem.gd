class_name Golem
extends CharacterBody3D
## The Mossbound Colossus.
##
## AI: walks you down and picks an attack every 0.2 s from those that fit the distance and
## the angle to you, weighted by what you're doing:
##   - standing beside or behind it invites a stomp
##   - rolling a lot invites the delayed slam
##   - drinking from your flask invites a punish
##   - keeping your distance invites the charge
## Moves have cooldowns and rarely repeat three times. Some chain straight into a follow-up.
## It backs off a step when you crowd its front. While winding up it turns to follow you; at
## the commit frame it stops, so a late roll to the side works.
##
## Phase two at half health: it roars (a shove that clears you off it), its core burns
## hotter, it moves and swings faster, chains more often, and adds the Core Burst.
##
## Hitboxes ride the bones (fists, forearms, chest) or the golem itself (shockwaves) and
## switch on for each attack's live frames. Frame numbers are at 30 fps, matching the
## Blender actions in assets/golem/source.

signal health_changed(value: float, max_value: float)
signal poise_broken
signal parried
signal phase_changed(phase: int)
signal awakened
## An attack has started (online, the host sends these to the replicas).
signal attack_started(attack_name: StringName)
## (Host) something a subclass's replicas must also do (BossNet relays it to apply_net_event).
signal net_event(kind: StringName, data: Variant)
signal died

enum State { DORMANT, CHASE, ATTACK, RECOVER, STAGGERED, DEAD, FLINCH }

const FPS := 30.0

## The knight it's after right now: the nearest, unless another has hurt it lately. In
## co-op it picks again from `players` every so often (_pick_target).
@export var target: Player
## Every knight in the fight (main.gd fills this; just the one in single player).
var players: Array[Player] = []
## Shown on the boss bar.
@export var display_name := "The Mossbound Colossus"
## What a weapon striking it sounds and looks like (player.gd reads this).
var hit_kind := &"stone"
## The sounds it makes, by role: a boss built on this script (the Executioner) swaps them.
var sounds := {
	&"wake": &"golem_roar", &"roar": &"golem_roar", &"windup": &"golem_grind", &"charge": &"golem_roar",
	&"whoosh": &"golem_sweep", &"step": &"golem_step", &"death": &"golem_death", &"struck": &"hit_stone_heavy",
}
@export var max_health := 1300.0
@export var walk_speed := 2.1
## Radians per second while walking.
@export var turn_rate := 1.9
@export var aggro_range := 18.0
@export var gravity := 24.0
## Off: the golem stands still unless told to attack (used by the tests).
@export var ai_enabled := true
## Seconds between attack decisions.
@export var think_interval := 0.2
## Pause after an attack before the next decision (seconds, randomised between).
@export var recover_time := Vector2(0.6, 1.3)
## Closer than this in front of it, it backs off a step.
@export var personal_space := 1.7

## A gunshot from closer than this, during an attack's parry window, parries it.
@export var parry_range := 9.0

@export_group("Phase two")
## Fraction of health where phase two starts.
@export var phase_two_at := 0.5
## Animation speed and walking speed in phase two.
@export var phase_two_speed := 1.15
@export var phase_two_walk := 1.35
## Recovery between attacks is this much shorter.
@export var phase_two_recover := 0.6

@export_group("Hit reactions")
## A hit doing at least this much damage, or this much poise damage, is heavy: a bigger shove and a
## jolt (its animation stops for `jolt_time`), and between its attacks a flinch.
@export var flinch_damage := 70.0
@export var flinch_poise := 30.0
@export var jolt_time := 0.08
## No flinching again for this long, so it can't be stunlocked.
@export var flinch_cooldown := 4.0

@export_group("Poise")
## Hidden meter; each hit takes its hitbox's poise_damage. At zero the golem kneels.
@export var max_poise := 120.0
## Seconds without being hit before poise starts refilling, and how fast it refills.
@export var poise_regen_delay := 5.0
@export var poise_regen := 20.0
## Frames of the Stagger animation (30 fps) when a critical hit can be landed.
@export var crit_window := Vector2(16, 100)
## Where a knight stands for the critical hit: this far in front of the golem.
@export var crit_distance := 2.1

## Attacks.
##   anim: the animation. range: distances (m) it starts the attack from. angle: how far off
##   its nose you can be (degrees). weight: base chance. cooldown: seconds before it can be
##   picked again. phase: first phase it's used in. track_until / track_rate: the frame it
##   stops turning toward you, and how fast it turns until then. windows: frames each
##   hitbox is live. impact: frame and kind of the big moment (shake, dust, sound).
##   whoosh: frame for the swing sound.
## Optional: hold [frame, seconds] freezes the windup (the delayed slam); move [from, to,
##   speed] drives it forward (the charge); chain {next, chance [phase 1, phase 2]} goes
##   straight into another attack; steps: frames with a footfall; parry [from, to]: frames
##   where a gunshot parries it (the moment before it lands).
var attacks := {
	&"Slam": {
		"anim": &"Slam", "range": Vector2(0.0, 5.2), "angle": 40.0, "weight": 1.0, "cooldown": 1.5, "phase": 1,
		"track_until": 30, "track_rate": 2.4,
		"windows": {&"fist_l": Vector2(44, 50), &"fist_r": Vector2(44, 50), &"shockwave": Vector2(46, 50)},
		"impact": 46, "impact_kind": &"slam", "whoosh": 41,
	},
	&"DelayedSlam": {
		"anim": &"Slam", "range": Vector2(0.0, 5.2), "angle": 40.0, "weight": 0.45, "cooldown": 6.0, "phase": 1,
		"track_until": 36, "track_rate": 2.0, "hold": Vector2(36, 0.8),
		"windows": {&"fist_l": Vector2(44, 50), &"fist_r": Vector2(44, 50), &"shockwave": Vector2(46, 50)},
		"impact": 46, "impact_kind": &"slam", "whoosh": 41,
	},
	&"Sweep": {
		"anim": &"Sweep", "range": Vector2(0.0, 4.2), "angle": 45.0, "weight": 1.0, "cooldown": 1.5, "phase": 1,
		"track_until": 26, "track_rate": 2.6,
		"windows": {&"hand_r": Vector2(33, 44), &"forearm_r": Vector2(33, 44)},
		"impact": -1, "whoosh": 33, "chain": {"next": &"SweepBack", "chance": [0.3, 0.65]},
		"parry": Vector2(24, 34),
	},
	&"SweepBack": {
		"anim": &"SweepBack", "range": Vector2(0.0, 4.2), "angle": 45.0, "weight": 0.5, "cooldown": 3.0, "phase": 1,
		"track_until": 26, "track_rate": 2.6,
		"windows": {&"hand_l": Vector2(33, 44), &"forearm_l": Vector2(33, 44)},
		"impact": -1, "whoosh": 33, "chain": {"next": &"Slam", "chance": [0.0, 0.4]},
		"parry": Vector2(24, 34),
	},
	&"Stomp": {
		"anim": &"Stomp", "range": Vector2(0.0, 3.6), "angle": 180.0, "weight": 0.25, "cooldown": 4.0, "phase": 1,
		"track_until": 8, "track_rate": 1.5,
		"windows": {&"stomp": Vector2(22, 26)},
		"impact": 22, "impact_kind": &"stomp", "whoosh": -1,
	},
	&"Charge": {
		"anim": &"Charge", "range": Vector2(6.5, 17.0), "angle": 25.0, "weight": 1.0, "cooldown": 7.0, "phase": 1,
		"track_until": 18, "track_rate": 3.0, "move": Vector3(20, 50, 12.0),
		"windows": {&"charge": Vector2(20, 46)},
		"impact": -1, "whoosh": 18, "steps": [20, 26, 32, 38, 44],
		"parry": Vector2(12, 40),
	},
	&"Burst": {
		"anim": &"Burst", "range": Vector2(0.0, 5.0), "angle": 180.0, "weight": 0.6, "cooldown": 10.0, "phase": 2,
		"track_until": 20, "track_rate": 1.5,
		"windows": {&"burst": Vector2(42, 46)},
		"impact": 42, "impact_kind": &"burst", "whoosh": -1, "glow_until": 42,
	},
	# the phase-two transition; never picked by the AI
	&"Roar": {
		"anim": &"Roar", "range": Vector2(0.0, 0.0), "angle": 0.0, "weight": 0.0, "cooldown": 0.0, "phase": 2,
		"track_until": 0, "track_rate": 0.0,
		"windows": {&"roar": Vector2(30, 34)},
		"impact": 30, "impact_kind": &"roar", "whoosh": -1,
	},
}

## bone "" = attached to the golem itself (offset in its local space, forward is -Z).
var hitbox_defs := {
	&"fist_l": {"bone": "hand.L", "offset": Vector3(0, 0.25, 0), "radius": 0.6, "damage": 42.0, "stagger": 2, "knockback": 7.0},
	&"fist_r": {"bone": "hand.R", "offset": Vector3(0, 0.25, 0), "radius": 0.6, "damage": 42.0, "stagger": 2, "knockback": 7.0},
	&"shockwave": {"bone": "", "offset": Vector3(0, 0.4, -2.6), "radius": 2.0, "damage": 24.0, "stagger": 1, "knockback": 6.0},
	&"hand_r": {"bone": "hand.R", "offset": Vector3(0, 0.25, 0), "radius": 0.7, "damage": 34.0, "stagger": 1, "knockback": 8.0},
	&"forearm_r": {"bone": "forearm.R", "offset": Vector3(0, 0.45, 0), "radius": 0.55, "damage": 34.0, "stagger": 1, "knockback": 8.0},
	&"hand_l": {"bone": "hand.L", "offset": Vector3(0, 0.25, 0), "radius": 0.7, "damage": 34.0, "stagger": 1, "knockback": 8.0},
	&"forearm_l": {"bone": "forearm.L", "offset": Vector3(0, 0.45, 0), "radius": 0.55, "damage": 34.0, "stagger": 1, "knockback": 8.0},
	&"stomp": {"bone": "", "offset": Vector3(0, 0.4, -0.3), "radius": 3.4, "damage": 30.0, "stagger": 2, "knockback": 9.0},
	&"charge": {"bone": "chest", "offset": Vector3(0, 0.1, 0), "radius": 1.35, "damage": 38.0, "stagger": 2, "knockback": 12.0},
	&"burst": {"bone": "", "offset": Vector3(0, 1.0, 0), "radius": 4.6, "damage": 44.0, "stagger": 2, "knockback": 12.0},
	&"roar": {"bone": "", "offset": Vector3(0, 1.0, 0), "radius": 4.2, "damage": 4.0, "stagger": 2, "knockback": 11.0},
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
var phase := 1
var hitboxes := {}
var hurtboxes: Array[Hurtbox] = []
## Tests: when 0..1, overrides every chain's chance.
var force_chain := -1.0

var _current := &""
var _attack_token := 0
var _impact_done := false
var _whooshed := false
var _hold_left := -1.0
var _hold_done := false
var _steps_done := 0
var _last_step_half := -1
var _recover_for := 1.0
var _last_attack := &""
var _repeats := 0
var _cooldowns := {}
var _think_left := 0.0
var _clock := 0.0
var _rolls: Array[float] = []
var _last_player_state := -1
var _behind_time := 0.0
var _backing_left := 0.0
var _phase_pending := false
var _last_hit_token := -1
var _lock_marker: Marker3D
var _flash_mat: StandardMaterial3D
var _flash_tween: Tween
var _poise_wait := 0.0
var _crit_taken := false
var _in_critical := false
var _recoil_tween: Tween
var _flinch_cd := 0.0
var _jolt_left := 0.0
var _jolt_speed := 1.0
## Online: this golem is a replica of the host's (see make_puppet and boss_net.gd).
var net_puppet := false
var net: BossNet
var _net_pos := Vector3.ZERO
var _net_vel := Vector3.ZERO
var _net_rot := 0.0
var _net_anim := &"Idle"
var _net_speed := 1.0
var _net_age := 0.0
var _net_has := false
var _threat := {}  # knight -> recent damage it has dealt, decaying
var _retarget_left := 0.0
var head_look: LookAtModifier3D
var _glow_mats: Array[BaseMaterial3D] = []
var _glow_base := 1.0
var _core_light: OmniLight3D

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
	_build_head_look()
	_find_glow()
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# additive: it adds warm light over the rock and keeps its shading (a blended overlay
	# flattens the model into a silhouette under the dim arena light)
	_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flash_mat.albedo_color = Color(0.5, 0.3, 0.15, 0.0)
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
		hu.set_meta("tag", StringName(d.get("tag", "")))  # a subclass can tell its parts apart (_hit_scale)
		hu.position = d.offset
		hu.add_child(_shape(d.radius, d.height))
		attach.call(d.bone).add_child(hu)
		hurtboxes.append(hu)

	_lock_marker = Marker3D.new()
	_lock_marker.name = "LockPoint"
	_lock_marker.position = Vector3(0, 0.35, 0)
	attach.call("chest").add_child(_lock_marker)

	_core_light = OmniLight3D.new()
	_core_light.name = "CoreLight"
	_core_light.light_color = Color(1.0, 0.5, 0.15)
	_core_light.light_energy = 0.8
	_core_light.omni_range = 5.0
	_core_light.position = Vector3(0, 0.4, 0.7)  # in front of the chest (bone space faces the other way)
	attach.call("chest").add_child(_core_light)


## Its head follows the target (about head height) while it's awake and on its feet.
func _build_head_look() -> void:
	head_look = LookAtModifier3D.new()
	head_look.name = "HeadLook"
	skeleton.add_child(head_look)
	head_look.bone_name = "head"
	head_look.forward_axis = SkeletonModifier3D.BONE_AXIS_PLUS_Z  # the model faces +Z inside its 180° turn
	head_look.primary_rotation_axis = Vector3.AXIS_Y
	head_look.use_secondary_rotation = true
	head_look.use_angle_limitation = true
	head_look.symmetry_limitation = true
	head_look.primary_limit_angle = deg_to_rad(50.0)
	head_look.primary_damp_threshold = 0.6
	head_look.secondary_limit_angle = deg_to_rad(25.0)
	head_look.secondary_damp_threshold = 0.6
	head_look.duration = 0.35
	head_look.influence = 0.0
	if target and target.head_point:
		head_look.target_node = head_look.get_path_to(target.head_point)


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


## The core, eyes and joint orbs share an emissive material; phase two turns it up.
func _find_glow() -> void:
	for i in mesh.mesh.get_surface_count():
		var m := mesh.get_active_material(i)
		if m is BaseMaterial3D and m.emission_enabled:
			_glow_mats.append(m)
			_glow_base = m.emission_energy_multiplier
	_set_glow(1.0)


func _set_glow(mult: float) -> void:
	for m in _glow_mats:
		m.emission_energy_multiplier = _glow_base * mult
		m.emission = Color(1.0, 0.42, 0.06).lerp(Color(1.0, 0.18, 0.04), clampf((mult - 1.0) / 2.0, 0.0, 1.0))
	if _core_light:
		_core_light.light_energy = 0.8 * mult


func glow_level() -> float:
	return _glow_mats[0].emission_energy_multiplier / _glow_base if not _glow_mats.is_empty() else 1.0


# ------------------------------------------------------------------ AI

func _physics_process(delta: float) -> void:
	state_time += delta
	_clock += delta
	for k in _cooldowns:
		_cooldowns[k] = maxf(_cooldowns[k] - delta, 0.0)
	_flinch_cd = maxf(_flinch_cd - delta, 0.0)
	if ai_enabled:
		_pick_target(delta)
	_watch_target(delta)
	if _phase_pending and state in [State.CHASE, State.RECOVER]:
		_enter_phase_two()

	match state:
		State.DORMANT:
			_stop()
			if ai_enabled and target and _to_target().length() < aggro_range:
				_awaken()
		State.CHASE:
			if net_puppet:
				_puppet_idle()
			else:
				_chase(delta)
		State.ATTACK:
			_attack(delta)
		State.STAGGERED:
			_stop()
			anim.speed_scale = 1.0
			if not _in_critical and (anim.current_animation != &"Stagger"):
				_recover_for = 0.4
				_enter(State.RECOVER)
		State.RECOVER:
			if net_puppet:
				_puppet_idle()
			else:
				_recover(delta)
		State.DEAD:
			_stop()
		State.FLINCH:
			_stop()
			anim.speed_scale = 1.0
			if not String(anim.current_animation).begins_with("Flinch"):
				_recover_for = 0.25
				_enter(State.RECOVER)
	# a heavy blow jolts it: the animation holds for a beat, even mid-attack
	if _jolt_left > 0.0:
		_jolt_left -= delta
		anim.speed_scale = 0.0 if _jolt_left > 0.0 else _jolt_speed
	if state != State.STAGGERED and state != State.DEAD:
		_poise_wait -= delta
		if _poise_wait <= 0.0:
			poise = minf(poise + poise_regen * delta, max_poise)
	if phase == 2 and state != State.ATTACK and state != State.DEAD:
		_set_glow(2.2 + 0.4 * sin(_clock * 3.0))  # the core throbs in phase two
	var look := 1.0 if state in [State.CHASE, State.RECOVER, State.ATTACK] and target and target.is_alive() else 0.0
	head_look.influence = move_toward(head_look.influence, look, delta * 2.5)
	if net_puppet:
		velocity.x = 0.0  # a replica goes where the host's golem is (_net_correct)
		velocity.z = 0.0
	if not is_on_floor():
		velocity.y -= gravity * delta
	move_and_slide()
	if net_puppet:
		_net_correct(delta)


func _enter(next: State) -> void:
	state = next
	state_time = 0.0


func _awaken() -> void:
	Sfx.play(sounds.wake, self, 2.0, 0.03)
	_enter(State.CHASE)
	awakened.emit()


## Every 1.5 s, or when its knight falls, go after the nearest living knight, favouring
## whoever has been hurting it. A 2 m margin keeps it from flip-flopping between two.
func _pick_target(delta: float) -> void:
	for k in _threat.keys():
		_threat[k] = maxf(_threat[k] - 40.0 * delta, 0.0)
	_retarget_left -= delta
	var lost := target == null or not is_instance_valid(target) or not target.is_alive()
	if not lost and _retarget_left > 0.0:
		return
	_retarget_left = 1.5
	var best: Player = null
	var best_score := INF
	var current := INF
	for k in players:
		if not is_instance_valid(k) or not k.is_alive():
			continue
		var score := global_position.distance_to(k.global_position) - minf(float(_threat.get(k, 0.0)) * 0.03, 4.0)
		if k == target:
			current = score
		if score < best_score:
			best_score = score
			best = k
	if best and (lost or best_score < current - 2.0):
		set_target(best)


func set_target(k: Player) -> void:
	target = k
	_rolls.clear()
	_behind_time = 0.0
	if head_look and k and k.head_point:
		head_look.target_node = head_look.get_path_to(k.head_point)


## Keep track of what the target is doing: rolls in the last few seconds, and how long
## they've been at its side or back.
func _watch_target(delta: float) -> void:
	if target == null:
		return
	var dodging := target.state in [Player.State.ROLL, Player.State.QUICKSTEP, Player.State.BACKSTEP]
	if dodging and _last_player_state != target.state:
		_rolls.append(_clock)
	_last_player_state = target.state
	while not _rolls.is_empty() and _clock - _rolls[0] > 3.0:
		_rolls.pop_front()
	var to := _to_target()
	if to.length() < 4.0 and _angle_to(to) > deg_to_rad(70.0):
		_behind_time += delta
	else:
		_behind_time = 0.0


func recent_rolls() -> int:
	return _rolls.size()


func _speed() -> float:
	return phase_two_speed if phase == 2 else 1.0


func _chase(delta: float) -> void:
	if not ai_enabled or target == null or not target.is_alive():
		_stop()
		_play(&"Idle")
		return
	var to := _to_target()
	var dist := to.length()
	var angle := _angle_to(to)
	# turn faster when you're behind it, and in phase two
	_turn_toward(to, turn_rate * (1.6 if angle > deg_to_rad(90.0) else 1.0) * _speed(), delta)

	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = think_interval
		var pick := choose_attack(dist, angle)
		if pick != &"":
			start_attack(pick)
			return

	var fwd := _forward()
	if dist > 2.6 and angle < deg_to_rad(70.0):
		var pace := walk_speed * (phase_two_walk if phase == 2 else 1.0) * clampf(1.0 - angle / deg_to_rad(70.0), 0.3, 1.0)
		velocity.x = fwd.x * pace
		velocity.z = fwd.z * pace
		_play(&"Walk")
		anim.speed_scale = phase_two_walk if phase == 2 else 1.0
		_footsteps()
	elif _wants_space(dist, angle, delta):
		_back_off()
	else:
		_stop()
		_play(&"Walk" if angle > 0.35 else &"Idle")
		anim.speed_scale = 1.0


## Crowded in front: start backing off, and keep going until there's room (or 1.2 s pass).
func _wants_space(dist: float, angle: float, delta: float) -> bool:
	if not ai_enabled or target == null or angle > deg_to_rad(60.0):
		_backing_left = 0.0
		return false
	if dist < personal_space and _backing_left <= 0.0:
		_backing_left = 1.2
	_backing_left -= delta
	if dist > personal_space + 0.8:
		_backing_left = 0.0
	return _backing_left > 0.0


## A step back when you're right in its face, walking backwards.
func _back_off() -> void:
	var fwd := _forward()
	velocity.x = -fwd.x * 1.2
	velocity.z = -fwd.z * 1.2
	if anim.current_animation != &"Walk" or anim.get_playing_speed() > 0.0:
		anim.play_backwards(&"Walk", 0.25)
	anim.speed_scale = 0.7
	_footsteps()


func _recover(delta: float) -> void:
	anim.speed_scale = 1.0
	var to := _to_target()
	_turn_toward(to, turn_rate * 0.6 * _speed(), delta)
	if _wants_space(to.length(), _angle_to(to), delta):
		_back_off()
	else:
		_stop()
		_play(&"Idle")
	if state_time >= _recover_for:
		_enter(State.CHASE)


## Pick an attack for the target at this distance and angle (radians), or none.
func choose_attack(dist: float, angle: float) -> StringName:
	var ang := rad_to_deg(angle)
	var options: Array[StringName] = []
	var weights: Array[float] = []
	var total := 0.0
	for key in attacks:
		var a: Dictionary = attacks[key]
		if a.weight <= 0.0 or phase < a.phase or _cooldowns.get(key, 0.0) > 0.0:
			continue
		if dist < a.range.x or dist > a.range.y or ang > a.angle:
			continue
		var w: float = a.weight
		if key == _last_attack and _repeats >= 1:
			w *= 0.25  # rarely the same move three times running
		w = _weight(key, w, dist)
		options.append(key)
		weights.append(w)
		total += w
	if options.is_empty():
		return &""
	if dist > 5.2:
		# out of reach of everything but the charge: sometimes just keep walking
		options.append(&"")
		weights.append(1.5)
		total += 1.5
	var r := randf() * total
	for i in options.size():
		r -= weights[i]
		if r <= 0.0:
			return options[i]
	return options[-1]


## The situational part of an attack's weight (a boss built on this script has its own).
func _weight(key: StringName, w: float, dist: float) -> float:
	if key == &"Stomp" and _behind_time > 0.6:
		w *= 10.0  # don't hide at its heels
	if key == &"DelayedSlam" and recent_rolls() >= 2:
		w *= 4.0  # catch panic rolls
	if target and target.state == Player.State.DRINK and key in [&"Charge", &"Sweep", &"Slam"]:
		w *= 3.0  # punish healing
	if key == &"Burst" and dist < 3.5:
		w *= 2.0
	return w


## Start an attack now (also used by the tests).
func start_attack(attack_name: StringName) -> void:
	var a: Dictionary = attacks[attack_name]
	_repeats = _repeats + 1 if attack_name == _last_attack else 0
	_last_attack = attack_name
	_current = attack_name
	_cooldowns[attack_name] = a.cooldown
	_attack_token += 1
	attack_started.emit(attack_name)
	for hb in hitboxes.values():
		hb.token = _attack_token
		hb.active = false
	_impact_done = false
	_whooshed = false
	_hold_left = -1.0
	_hold_done = false
	_steps_done = 0
	match attack_name:
		&"Roar":
			Sfx.play(sounds.roar, self, 5.0, 0.0)
		&"Charge":
			Sfx.play(sounds.charge, self, -4.0, 0.1)
		_:
			Sfx.play(sounds.windup, self, -3.0)
	anim.play(a.anim, 0.15)
	anim.seek(0.0, true)
	anim.speed_scale = _speed()
	_stop()
	_enter(State.ATTACK)


func _attack(delta: float) -> void:
	_stop()
	var a: Dictionary = attacks[_current]
	var frame := anim.current_animation_position * FPS

	# the delayed slam freezes at the top of its windup
	var holding := false
	if a.has("hold") and not _hold_done and frame >= a.hold.x:
		if _hold_left < 0.0:
			_hold_left = a.hold.y
		_hold_left -= delta
		holding = _hold_left > 0.0
		if not holding:
			_hold_done = true
	anim.speed_scale = 0.0 if holding else _speed()

	if (frame < a.track_until or holding) and target:
		_turn_toward(_to_target(), a.track_rate * _speed(), delta)
	for key in hitboxes:
		var w: Vector2 = a.windows.get(key, Vector2(-1, -1))
		hitboxes[key].active = frame >= w.x and frame < w.y
	_attack_extra(a, frame, delta)

	if a.has("move"):
		var m: Vector3 = a.move
		if frame >= m.x and frame < m.y:
			# ease in and out of the run
			var u := (frame - m.x) / (m.y - m.x)
			var pace := m.z * _speed() * clampf(minf(u * 5.0, (1.0 - u) * 3.0), 0.0, 1.0)
			var fwd := _forward()
			velocity.x = fwd.x * pace
			velocity.z = fwd.z * pace
	if a.has("steps") and _steps_done < a.steps.size() and frame >= a.steps[_steps_done]:
		_steps_done += 1
		Sfx.play(sounds.step, self, 0.0, 0.08)
		Game.shake(0.12)
	if a.has("parry"):
		# the tell: the core flares for as long as a gunshot would parry
		var base := 2.2 if phase == 2 else 1.0
		_set_glow(base * (2.2 if frame >= a.parry.x and frame <= a.parry.y else 1.0))
	if a.has("glow_until"):
		# the core swells before the burst
		_set_glow(lerpf(2.2, 6.0, clampf(frame / a.glow_until, 0.0, 1.0)) if frame < a.glow_until + 4 else 2.2)

	if a.whoosh >= 0 and not _whooshed and frame >= a.whoosh:
		_whooshed = true
		Sfx.play(sounds.whoosh, self, 0.0, 0.05)
	if a.impact >= 0 and not _impact_done and frame >= a.impact:
		_impact_done = true
		_on_impact(a.get("impact_kind", &"slam"))

	var length := anim.get_animation(a.anim).length * FPS
	if not holding and (anim.current_animation != a.anim or frame >= length - 0.5):
		for hb in hitboxes.values():
			hb.active = false
		if _try_chain(a):
			return
		var r := randf_range(recover_time.x, recover_time.y)
		_recover_for = r * (phase_two_recover if phase == 2 else 1.0)
		_play(&"Idle")
		_enter(State.RECOVER)


## Go straight into the attack's follow-up, if it has one and the dice and distance allow.
func _try_chain(a: Dictionary) -> bool:
	if not a.has("chain") or not ai_enabled or target == null or not target.is_alive() or _phase_pending:
		return false
	var next: StringName = a.chain.next
	var chance: float = a.chain.chance[phase - 1] if force_chain < 0.0 else force_chain
	var b: Dictionary = attacks[next]
	var to := _to_target()
	if randf() >= chance or to.length() > b.range.y + 0.5 or phase < b.phase:
		return false
	start_attack(next)
	return true


func _on_impact(kind: StringName) -> void:
	# shake by how close the knight on this screen is
	var viewer: Node3D = Game.local_player if is_instance_valid(Game.local_player) else target
	var dist := viewer.global_position.distance_to(global_position) if viewer else 10.0
	match kind:
		&"slam":
			var at: Vector3 = hitboxes[&"shockwave"].global_position
			at.y = 0.05
			Game.shake(clampf(0.9 - viewer.global_position.distance_to(at) * 0.07, 0.15, 0.9) if viewer else 0.5)
			Sfx.play(&"slam_impact", at, 3.0, 0.03)
			Fx.dust(get_parent(), at, 1.4)
		&"stomp":
			var at := global_position + _forward() * 0.6
			Game.shake(clampf(0.8 - dist * 0.06, 0.15, 0.8))
			Sfx.play(&"slam_impact", at, 0.0, 0.08)
			Fx.dust(get_parent(), at, 2.6)
		&"burst":
			Game.shake(1.0)
			Sfx.play(&"poise_break", self, 4.0, 0.0)
			Sfx.play(&"slam_impact", self, 4.0, 0.0)
			Fx.burst(get_parent(), get_lock_point(), &"crit", Vector3.UP)
			Fx.dust(get_parent(), global_position, 4.0)
		&"roar":
			Game.shake(0.8)
			Fx.dust(get_parent(), global_position, 3.0)


# ------------------------------------------------------------------ phase two

const NIGHTMARE_HEALTH := 1.35
const NIGHTMARE_DAMAGE := 1.3
const NIGHTMARE_PACE := 1.1
var nightmare := false


func _check_phase() -> void:
	if phase == 1 and health > 0.0 and health <= max_health * phase_two_at:
		_phase_pending = true


func _enter_phase_two() -> void:
	_phase_pending = false
	phase = 2
	poise = max_poise
	_set_glow(2.2)
	phase_changed.emit(2)
	start_attack(&"Roar")


## Nightmare mode: tougher, harder-hitting, faster, and into its second phase as soon as it wakes.
## Call before the party scales its health (main.gd does, in _apply_mode()).
func apply_nightmare() -> void:
	nightmare = true
	max_health *= NIGHTMARE_HEALTH
	health = max_health
	phase_two_speed *= NIGHTMARE_PACE
	for hb in hitboxes.values():
		hb.damage *= NIGHTMARE_DAMAGE
	if not net_puppet:
		awakened.connect(func() -> void: _phase_pending = true)  # replicas hear of phase two from the host


## Back to phase one, full health (the tests use this between checks).
func reset_fight() -> void:
	phase = 1
	_phase_pending = false
	_cooldowns.clear()
	_rolls.clear()
	_behind_time = 0.0
	health = max_health
	health_changed.emit(health, max_health)  # the HUD tracks health through this signal
	poise = max_poise
	_set_glow(1.0)
	anim.speed_scale = 1.0


# ------------------------------------------------------------------ getting hit

## Called by a Hurtbox. Bosses don't flinch; they flash and take the damage.
func take_hit(hitbox: Hitbox, hurt: Hurtbox) -> bool:
	if state == State.DEAD:
		return false
	if hitbox.token != 0 and hitbox.token == _last_hit_token:
		return false
	_last_hit_token = hitbox.token
	var from := hitbox.source.global_position if hitbox.source else hitbox.global_position
	var scale := _hit_scale(hurt, from)
	var damage := hitbox.damage * hurt.damage_multiplier * scale.x
	var poise_damage := hitbox.poise_damage * hurt.damage_multiplier * scale.y
	if net_puppet:
		# a replica: show the hit, and let the host's golem take it
		_flash()
		_react(from, damage, poise_damage)
		net.forward_hit(damage, poise_damage, hitbox.stagger, hitbox.token, from, String(hitbox.source.name) if hitbox.source else "")
		return true
	return _apply_hit(damage, poise_damage, from, hitbox.source)


## Multipliers on a hit's damage (x) and poise damage (y) by where it struck (a subclass's shield or
## weak spot). Runs on the attacker's machine, before a replica forwards the hit.
func _hit_scale(_hurt: Hurtbox, _from: Vector3) -> Vector2:
	return Vector2.ONE


## (Host) a hit a client's knight landed on its replica.
func net_hit(damage: float, poise_damage: float, _stagger: int, token: int, from: Vector3, source: Node) -> void:
	if state == State.DEAD or (token != 0 and token == _last_hit_token):
		return
	_last_hit_token = token
	_apply_hit(damage, poise_damage, from, source)


func _apply_hit(damage: float, poise_damage: float, from: Vector3, source: Node) -> bool:
	if source is Player:
		_threat[source] = float(_threat.get(source, 0.0)) + damage
	health = maxf(health - damage, 0.0)
	health_changed.emit(health, max_health)
	_flash()
	var heavy := _react(from, damage, poise_damage)
	Game.hit_stop(0.05)
	Game.shake(0.12)
	if state == State.DORMANT:
		_awaken()
	if health <= 0.0:
		_die()
		return true
	_check_phase()
	# no stagger during the roar, and no stagger while already down
	if state != State.STAGGERED and _current != &"Roar":
		poise -= poise_damage
		_poise_wait = poise_regen_delay
		if poise <= 0.0:
			_break_poise()
			return true
	if heavy:
		_try_flinch(from)
	return true


## How a hit shows: a shove away from the blow, bigger for a heavy one, which also jolts it (on every
## machine: replicas call this for the hits they forward). Returns whether the hit was heavy.
func _react(from: Vector3, damage: float, poise_damage: float) -> bool:
	var heavy := damage >= flinch_damage or poise_damage >= flinch_poise
	_recoil(from, 0.22 if heavy else 0.07)
	if heavy and state != State.DEAD:
		if _jolt_left <= 0.0:
			_jolt_speed = anim.speed_scale
		_jolt_left = jolt_time
	return heavy


## (Host) a heavy hit between its attacks makes it flinch away from the blow, unless it flinched
## a moment ago. Mid-attack it only jolts: its attacks carry on (bosses don't get stunlocked).
func _try_flinch(from: Vector3) -> void:
	if net_puppet or state not in [State.CHASE, State.RECOVER] or _flinch_cd > 0.0 or _phase_pending:
		return
	var side := _side_of(from)
	_flinch(side)
	net_event.emit(&"flinch", side)


## Which side a blow came from: 1 its right, -1 its left (the node faces -Z, so +X is its right).
func _side_of(from: Vector3) -> int:
	var local := global_basis.inverse() * (from - global_position)
	return 1 if local.x > 0.0 else -1


func _flinch(side: int) -> void:
	var clip := &"FlinchR" if side > 0 else &"FlinchL"
	if not anim.has_animation(clip):
		push_warning("%s: no %s animation; it won't flinch" % [name, clip])
		return
	_flinch_cd = flinch_cooldown
	_jolt_left = 0.0
	_stop()
	anim.play(clip, 0.06)
	anim.seek(0.0, true)
	anim.speed_scale = 1.0
	_enter(State.FLINCH)


## True while the current attack can be parried by a gunshot.
func in_parry_window() -> bool:
	if state != State.ATTACK or _current == &"":
		return false
	var a: Dictionary = attacks[_current]
	if not a.has("parry"):
		return false
	var frame := anim.current_animation_position * FPS
	return frame >= a.parry.x and frame <= a.parry.y


## A gunshot hit it. In a parry window, it's knocked to its knees, open to a critical hit.
func on_shot(_shooter: Node3D, distance: float) -> void:
	if net_puppet:
		net.forward_shot(distance)  # the host decides whether it parried
		return
	if distance > parry_range or not in_parry_window():
		return
	Sfx.play(&"parry", self, 2.0, 0.0)
	Game.hit_stop(0.15)
	Fx.burst(get_parent(), get_lock_point(), &"crit", Vector3.UP)
	_break_poise()
	parried.emit()


## Poise gone: drops to one knee, core exposed, open to a critical hit.
func _break_poise() -> void:
	for hb in hitboxes.values():
		hb.active = false
	_set_glow(2.2 if phase == 2 else 1.0)  # a parry can land mid-tell
	poise = max_poise
	_crit_taken = false
	_in_critical = false
	_current = &""
	anim.play(&"Stagger", 0.1)
	anim.seek(0.0, true)
	anim.speed_scale = 1.0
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


## A knight has started a critical hit: hold the kneel until it's over.
func begin_critical() -> void:
	_crit_taken = true
	_in_critical = true
	anim.pause()
	if net_puppet:
		net.forward_critical(&"begin")
	elif net:
		net.broadcast_critical(true)


func receive_critical(damage: float) -> void:
	if state == State.DEAD:
		return
	if net_puppet:
		_flash()
		Sfx.play(sounds.struck, self)
		net.forward_critical(&"damage", damage)
		return
	health = maxf(health - damage, 0.0)
	health_changed.emit(health, max_health)
	_flash()
	Sfx.play(sounds.struck, self)
	if health <= 0.0:
		_die()
	else:
		_check_phase()


## The critical hit is finished: get up.
func end_critical() -> void:
	_release_critical()
	if net_puppet:
		net.forward_critical(&"end")
	elif net:
		net.broadcast_critical(false)


func _release_critical() -> void:
	_in_critical = false
	if state == State.STAGGERED:
		anim.play(&"Stagger")
		anim.seek(maxf(anim.current_animation_position, crit_window.y / FPS), true)


## A small shove of the model away from the blow (it doesn't flinch, but it does feel it).
func _recoil(from: Vector3, amount := 0.07) -> void:
	var away := global_position - from
	away.y = 0.0
	if away.length() < 0.01:
		return
	if _recoil_tween:
		_recoil_tween.kill()
	model.position = global_basis.inverse() * away.normalized() * amount
	_recoil_tween = create_tween()
	_recoil_tween.tween_property(model, "position", Vector3.ZERO, 0.18 + amount).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _flash() -> void:
	if _flash_tween:
		_flash_tween.kill()
	_flash_mat.albedo_color.a = 0.5
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_mat, "albedo_color:a", 0.0, 0.15)


func _die() -> void:
	_enter(State.DEAD)
	for hb in hitboxes.values():
		hb.active = false
	for hu in hurtboxes:
		hu.set_deferred("monitorable", false)
	remove_from_group("lock_target")
	Sfx.play(sounds.death, self, 3.0, 0.0)
	var fade := create_tween()
	fade.tween_method(_set_glow, glow_level(), 0.0, 2.5)
	_death_motion()
	Game.shake(0.6)
	died.emit()


## How it falls: the golem tips and sinks into the floor (a boss with a Death animation plays it).
func _death_motion() -> void:
	anim.pause()
	var t := create_tween().set_parallel()
	t.tween_property(model, "rotation:x", deg_to_rad(-22.0), 2.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(model, "position:y", -1.6, 3.0).set_delay(0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## Per-frame extras for one attack (the Executioner's chain spin moves its own hitbox here).
func _attack_extra(_a: Dictionary, _frame: float, _delta: float) -> void:
	pass


## (Replica) the host's boss did something a subclass defines (net_event).
func apply_net_event(kind: StringName, data: Variant) -> void:
	if kind == &"flinch" and state not in [State.DEAD, State.STAGGERED]:
		_flinch(int(data))


# ------------------------------------------------------------------ helpers

func is_alive() -> bool:
	return state != State.DEAD


func get_lock_point() -> Vector3:
	return _lock_marker.global_position


func _to_target() -> Vector3:
	if target == null:
		return Vector3.ZERO
	var v := target.global_position - global_position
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
		Sfx.play(sounds.step, self, -2.0, 0.08)
		Game.shake(0.06)
	_last_step_half = half


func _play(anim_name: StringName) -> void:
	if anim.current_animation != anim_name or anim.get_playing_speed() < 0.0:
		anim.play(anim_name, 0.25)


# ------------------------------------------------------------------ online (see docs/online.md)

## A replica of the host's golem: no AI of its own; the host tells it what to do (BossNet).
func make_puppet() -> void:
	net_puppet = true
	ai_enabled = false


func net_snapshot() -> Dictionary:
	return {"p": global_position, "v": velocity, "r": rotation.y, "s": state, "h": health, "mh": max_health,
		"a": anim.current_animation, "sp": anim.get_playing_speed(), "ph": phase,
		"t": String(target.name) if target else ""}


func apply_snapshot(d: Dictionary) -> void:
	_net_pos = d.p
	_net_vel = d.v
	_net_rot = d.r
	_net_anim = StringName(d.a)
	_net_speed = d.sp
	_net_age = 0.0
	if not _net_has:
		_net_has = true
		global_position = d.p
		rotation.y = d.r
		reset_physics_interpolation()
	if not is_equal_approx(health, d.h) or not is_equal_approx(max_health, d.mh):
		max_health = d.mh
		health = d.h
		health_changed.emit(health, max_health)
	if int(d.ph) != phase:
		net_phase(int(d.ph))
	var t := get_parent().get_node_or_null(String(d.t)) as Player if String(d.t) != "" else null
	if t and t != target:
		set_target(t)
	var s: int = d.s
	if s == State.DEAD and state != State.DEAD:
		_die()
	elif state == State.DORMANT and s != State.DORMANT:
		net_awaken()
	elif state in [State.CHASE, State.RECOVER] and s in [State.CHASE, State.RECOVER]:
		state = s as State


## What the host's golem is doing between attacks: walking, standing, backing off.
func _puppet_idle() -> void:
	_stop()
	if _net_anim != &"Idle" and _net_anim != &"Walk":
		return
	var back := _net_speed < 0.0
	if anim.current_animation != _net_anim or (anim.get_playing_speed() < 0.0) != back:
		if back:
			anim.play_backwards(_net_anim, 0.25)
		else:
			anim.play(_net_anim, 0.25)
	anim.speed_scale = maxf(absf(_net_speed), 0.1)
	if _net_anim == &"Walk":
		_footsteps()


func _net_correct(delta: float) -> void:
	if not _net_has:
		return
	_net_age += delta
	var want := _net_pos + _net_vel * minf(_net_age, 0.25)
	var err := want - global_position
	if err.length() > 3.0:
		global_position = want
		reset_physics_interpolation()
	else:
		global_position += err * minf(1.0, 10.0 * delta)
	rotation.y = lerp_angle(rotation.y, _net_rot, minf(1.0, 10.0 * delta))


func net_awaken() -> void:
	if state == State.DORMANT:
		_awaken()


func net_phase(n: int) -> void:
	if n == phase:
		return
	phase = n
	_set_glow(2.2)
	phase_changed.emit(n)


func net_critical(begin: bool) -> void:
	if begin:
		_crit_taken = true
		_in_critical = true
		anim.pause()
	else:
		_release_critical()
