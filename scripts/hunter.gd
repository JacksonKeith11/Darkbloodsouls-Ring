class_name Hunter
extends Player
## The Fallen Hunter, the second boss: the knight itself (player.gd), driven by an AI
## instead of the controls. It has every move you have (quicksteps and rolls with i-frames,
## combos, charged heavies, transform attacks, the gun, the flask, a weapon skill) and the
## same timings, so it plays by your rules.
##
## The AI only presses buttons: it sets a movement direction (_move_input) and calls
## request() the way the controls do, and player.gd does the rest. Each decision (every
## think_interval) it:
##   - punishes an opening (you drinking, staggered, or recovering from a swing)
##   - answers your swings, once per swing: a quickstep aside, or a gun parry in your windup
##   - backs off and drinks when it's low and has flasks
##   - in reach: a combo of 1-3 swings (sometimes ending in a transform attack), a charged
##     heavy, its skill, or a sidestep
##   - mid-range: closes in, circles, rolls in, shoots, or switches to its long form
## It circles you at circle_distance while it waits.
##
## As a boss it doesn't use the knight's hit reactions: light hits make it flinch, but a
## third hit within flinch_window doesn't, and it slips away instead (no stunlocks).
## Poise damage builds up; at zero, or when shot in an attack's windup or while drinking,
## it drops to one knee, open to a critical hit. At half health it roars into a frenzy:
## harder hits and faster decisions for the rest of the fight.

signal awakened
signal phase_changed(phase: int)
signal poise_broken
signal parried

## The knight it's after right now. In co-op it picks again from `players` every so often:
## the nearest, unless another has hurt it lately (_pick_target).
@export var target: Player
## Every knight in the fight (main.gd fills this).
var players: Array[Player] = []
@export var display_name := "The Fallen Hunter"
## Off: it stands still (the title screen, and the tests until they want it to fight).
@export var ai_enabled := true
@export var weapon_id := &"saw_cleaver"
@export var boss_health := 760.0
## Its flasks: how many, and how much of its health each one restores.
@export var boss_flasks := 2
@export var boss_flask_heal := 0.18
## It notices you within this distance (the whole arena).
@export var aggro_range := 30.0

@export_group("AI")
## Seconds between decisions, in phase one and phase two.
@export var think_interval := Vector2(0.22, 0.14)
## How far it likes to stand from you while it circles.
@export var circle_distance := 3.6
## Chance it answers one of your swings with a quickstep / a gun parry (phase one, phase two).
@export var dodge_chance := Vector2(0.4, 0.6)
@export var parry_chance := Vector2(0.15, 0.25)
## Below this fraction of health, with flasks left and room to breathe, it drinks.
@export var drink_below := 0.35

@export_group("Poise")
@export var max_poise := 100.0
@export var poise_regen_delay := 3.0
@export var poise_regen := 25.0
## A third flinching hit within this many seconds doesn't flinch: it slips away instead.
@export var flinch_window := 1.4
@export var flinch_time := 0.3
## A gunshot from closer than this, in an attack's windup or a drink, parries it.
@export var parry_range := 9.0
## After a poise break it kneels: a critical hit can start until kneel_hold, and it's back
## on its feet at kneel_total (seconds).
@export var kneel_hold := 2.0
@export var kneel_total := 2.55
## Where you stand for the critical hit: this far in front of it.
@export var crit_distance := 1.25

@export_group("Phase two")
@export var phase_two_at := 0.5
## The frenzy's multipliers on its damage and poise damage, for the rest of the fight.
@export var frenzy_damage := 1.25
@export var frenzy_poise := 1.2

const KNEEL_LENGTH := 76.0 / 30.0  # the Kneel animation (assets/knight/source/build_knight.py)

var phase := 1
var poise: float
var rng := RandomNumberGenerator.new()
## What a hit on it sounds and looks like: the player's swing leaves that to take_hit().
var hit_kind := &"blood"
var _awake := false
var _kneeling := false
var _in_critical := false
var _crit_taken := false
var _poise_wait := 0.0
var _flinches: Array[float] = []
var _clock := 0.0
var _think_left := 0.0
var _ai_move := Vector3.ZERO
var _mode := &"circle"
var _circle_dir := 1.0
var _dodge_dir := Vector3.ZERO
var _dodge_until := 0.0
var _combo_left := 0
var _swing_id := 0
var _combo_asked := -1
var _hold_heavy_until := 0.0
var _seen_swing := -1
var _phase_pending := false
var _threat := {}
var _retarget_left := 0.0
## Online: the link to the host's Hunter (boss_net.gd). Its moves travel by its KnightNet.
var net: BossNet
var _frenzy_move: Dictionary
var _flash_mat: StandardMaterial3D
var _flash_tween: Tween
var _visor_mat: StandardMaterial3D
var _visor_light: OmniLight3D
var _visor_colour := Color(1.0, 0.16, 0.1)
var _visor_energy := 0.6


func _ready() -> void:
	super._ready()
	rng.randomize()
	equip(weapon_id)
	max_health = boss_health
	health = boss_health
	max_flasks = boss_flasks
	flasks = boss_flasks
	flask_heal = boss_health * boss_flask_heal
	poise = max_poise
	trail.color = Color(1.0, 0.35, 0.3, 0.3)
	_frenzy_move = WeaponData.skill("Frenzy", 0, WeaponData.move(&"Frenzy", 0.4, 0.1, 0.7, 0, 0, 0.0, 0),
		{"no_hit": true, "buff": {"damage": frenzy_damage, "poise": frenzy_poise, "rally": 1.0, "time": 1.0e9}})
	_dress()


## The same knight, fallen: blackened steel, a cloak gone dark, and a red glow in the visor.
func _dress() -> void:
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flash_mat.albedo_color = Color(0.6, 0.2, 0.15, 0.0)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		mi.material_overlay = _flash_mat
		for i in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(i) as StandardMaterial3D
			if m and not m.emission_enabled:
				m.albedo_color = Color(0.36, 0.34, 0.4)
	var head := BoneAttachment3D.new()
	head.name = "VisorAttach"
	head.bone_name = "head"
	skeleton.add_child(head)
	var slit := MeshInstance3D.new()
	slit.name = "Visor"
	var box := BoxMesh.new()
	box.size = Vector3(0.15, 0.022, 0.012)
	slit.mesh = box
	_visor_mat = StandardMaterial3D.new()
	_visor_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_visor_mat.albedo_color = Color(1.0, 0.16, 0.1)
	slit.material_override = _visor_mat
	slit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slit.position = Vector3(0, 0.19, 0.118)  # the helm's eye slit, in the head bone's space (front is +Z)
	head.add_child(slit)
	_visor_light = OmniLight3D.new()
	_visor_light.light_color = Color(1.0, 0.2, 0.12)
	_visor_light.light_energy = 0.6
	_visor_light.omni_range = 1.4
	_visor_light.position = Vector3(0, 0.19, 0.2)
	head.add_child(_visor_light)


func _physics_process(delta: float) -> void:
	_clock += delta
	if state != State.DEAD:
		_tick_poise(delta)
		_think(delta)
		_tell()
	super._physics_process(delta)


## The parry tell: the visor flares white-hot for as long as a gunshot would parry it.
func _tell() -> void:
	var open := in_parry_window()
	_visor_mat.albedo_color = _visor_colour.lerp(Color(1.0, 0.85, 0.65), 0.7) if open else _visor_colour
	_visor_light.light_energy = _visor_energy * (4.0 if open else 1.0)
	_visor_light.omni_range = 2.6 if open else 1.4


# ------------------------------------------------------------------ the AI's "controls"

func _read_buttons(delta: float) -> void:
	if net_puppet:
		super._read_buttons(delta)
		return
	_heavy_held = _clock < _hold_heavy_until
	_sprinting = _awake and _mode == &"approach" and _distance() > 6.0 and stamina > 30.0


func _move_input() -> Vector3:
	if net_puppet:
		return net_move
	return _ai_move if _awake and state != State.DEAD else Vector3.ZERO


func _move_key(m: Dictionary) -> String:
	return "frenzy" if is_same(m, _frenzy_move) else super._move_key(m)


func _move_from_key(key: String) -> Dictionary:
	return _frenzy_move if key == "frenzy" else super._move_from_key(key)


## A replica kneels through _break_poise (so it can be critically hit here too).
func apply_action(kind: StringName, d: Dictionary) -> void:
	if kind == &"stagger" and StringName(d.anim) == &"Kneel":
		if not _kneeling:
			_break_poise()
		return
	super.apply_action(kind, d)


## Only the player can be critically hit... and the player can't be.
func _find_crit_target() -> Node3D:
	return null


func _start_attack(m: Dictionary) -> void:
	_swing_id += 1
	super._start_attack(m)


# ------------------------------------------------------------------ the AI

func _think(delta: float) -> void:
	if not ai_enabled:
		_ai_move = Vector3.ZERO
		return
	_pick_target(delta)
	if target == null:
		_ai_move = Vector3.ZERO
		return
	if not _awake:
		if _distance() > aggro_range:
			return
		_wake()
	if not target.is_alive():
		_ai_move = Vector3.ZERO
		_combo_left = 0
		_set_lock(null)
		return
	if lock_target != target:
		_set_lock(target)
	if _phase_pending and state == State.MOVE:
		_frenzy()
		return
	_steer()
	_continue_combo()
	_answer_swing()
	_think_left -= delta
	if _think_left > 0.0:
		return
	_think_left = think_interval.x if phase == 1 else think_interval.y
	_decide()


## Every 1.5 s, or when its knight falls, go after the nearest living knight, favouring
## whoever has been hurting it (a 2 m margin keeps it from flip-flopping).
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
		target = best
		_seen_swing = -1
		if _awake:
			_set_lock(best)


## Nightmare mode: tougher, harder-hitting, quicker to decide, and frenzied as soon as it wakes.
func apply_nightmare() -> void:
	nightmare = true
	max_health *= Golem.NIGHTMARE_HEALTH
	health = max_health
	damage_scale *= Golem.NIGHTMARE_DAMAGE
	think_interval *= 1.0 / Golem.NIGHTMARE_PACE
	if not net_puppet:
		awakened.connect(func() -> void: _phase_pending = true)


var nightmare := false


func _wake() -> void:
	_awake = true
	_set_lock(target)
	Sfx.play(&"transform", self, -2.0)
	awakened.emit()


## Where it walks: toward you, away, or round you holding its distance; a dodge it has
## asked for wins for a moment, so the dodge goes the way it meant.
func _steer() -> void:
	if _clock < _dodge_until:
		_ai_move = _dodge_dir
		return
	var to := _to_target()
	var dist := to.length()
	var dir := to / maxf(dist, 0.01)
	var side := Vector3(-dir.z, 0, dir.x) * _circle_dir
	match _mode:
		&"approach":
			_ai_move = dir
		&"retreat":
			_ai_move = (-dir + side * 0.4).normalized()
		_:
			var radial := clampf((dist - circle_distance) * 0.8, -1.0, 1.0)
			_ai_move = (side + dir * radial).normalized() * 0.8


## Keep a combo going: one more press per swing, once the blade is out (sometimes the last
## one is a transform attack).
func _continue_combo() -> void:
	if state != State.ATTACK or _combo_left <= 0 or _combo_asked == _swing_id:
		return
	if state_time - _charge < float(_move.windup):
		return
	_combo_asked = _swing_id
	_combo_left -= 1
	request(&"transform" if _combo_left == 0 and rng.randf() < 0.3 else &"attack")


## Once per swing of yours: a quickstep aside, or, with time left in your windup, a shot.
func _answer_swing() -> void:
	if target.state != State.ATTACK or target._move.get("no_hit", false):
		return
	var swing: int = target.sword_hitbox.token
	if swing == _seen_swing:
		return
	_seen_swing = swing
	if state != State.MOVE:
		return
	var dist := _distance()
	var windup_left: float = float(target._move.windup) - (target.state_time - target._charge)
	var parry := parry_chance.x if phase == 1 else parry_chance.y
	var dodge := dodge_chance.x if phase == 1 else dodge_chance.y
	var r := rng.randf()
	if r < parry and can_shoot() and dist <= parry_range and windup_left > shoot_fire_at + 0.03:
		request(&"shoot")
	elif r < parry + dodge and dist < 5.0 and stamina > 0.0:
		_dodge_aside()


func _dodge_aside() -> void:
	var dir := _to_target().normalized()
	_dodge_dir = Vector3(-dir.z, 0, dir.x) * (1.0 if rng.randf() < 0.5 else -1.0)
	_dodge_until = _clock + 0.35
	request(&"roll")


func _dodge_away() -> void:
	_dodge_dir = -_to_target().normalized()
	_dodge_until = _clock + 0.35
	request(&"roll")


func _decide() -> void:
	if state != State.MOVE:
		return
	var dist := _distance()
	var reach := _reach()
	if dist < reach + 0.5 and _target_open():
		_attack_string()
		return
	if health < max_health * drink_below and flasks > 0:
		if dist > 5.0 and target.state != State.ATTACK:
			request(&"drink")
		else:
			_mode = &"retreat"
		return
	if stamina < 25.0:
		_mode = &"retreat" if dist < 3.0 else &"circle"
		return
	var r := rng.randf()
	if dist <= reach:
		var aggro := 0.55 if phase == 1 else 0.65
		if r < aggro:
			_attack_string()
		elif r < aggro + 0.12:
			_hold_heavy_until = _clock + rng.randf_range(0.0, 0.7)
			request(&"heavy")
		elif r < aggro + 0.2 and blood >= skill_data().blood:
			request(&"skill")
		elif r < aggro + 0.3:
			_dodge_aside()
		else:
			_mode = &"circle"
			if rng.randf() < 0.4:
				_circle_dir *= -1.0
	elif dist <= 7.0:
		if r < 0.1 and can_shoot():
			request(&"shoot")
		elif r < 0.17 and not form_data().two_handed and dist > 4.0:
			request(&"transform")
		elif r < 0.24 and dist > 3.5 and stamina > 40.0:
			_dodge_dir = _to_target().normalized()  # locked on, straight at you is a roll
			_dodge_until = _clock + 0.35
			request(&"roll")
		elif r < 0.65:
			_mode = &"approach"
		else:
			_mode = &"circle"
			if rng.randf() < 0.3:
				_circle_dir *= -1.0
	else:
		_mode = &"approach"
		if can_shoot() and r < 0.08:
			request(&"shoot")


func _attack_string() -> void:
	_combo_left = rng.randi_range(0, 2) + (1 if phase == 2 else 0)
	_mode = &"circle"
	request(&"attack")


## You've left an opening: drinking, staggered, recovering from a swing or a shot.
func _target_open() -> bool:
	match target.state:
		State.DRINK, State.STAGGER, State.SHOOT:
			return true
		State.ATTACK:
			return target.state_time - target._charge > float(target._move.windup) + float(target._move.active)
	return false


## How far its light attack reaches a knight, centre to centre: the blade's far end along the
## grip plus about a metre (arm, lunge, your body). Measured: the cleaver lands at 1.6 m and
## misses at 1.8 (1.71 here); the extended saw reaches past 2.8 m (2.55 here).
func _reach() -> float:
	var hb: Array = form_data().hitbox
	return hb[0] + hb[1] * 0.5 + 1.0


func _to_target() -> Vector3:
	if target == null:
		return Vector3.FORWARD
	var v := target.global_position - global_position
	v.y = 0.0
	return v


func _distance() -> float:
	return _to_target().length()


# ------------------------------------------------------------------ phase two

func _frenzy() -> void:
	_phase_pending = false
	phase = 2
	_combo_left = 0
	_start_attack(_frenzy_move)
	Game.shake(0.3)
	_visor_colour = Color(1.0, 0.3, 0.12)
	_visor_energy = 1.6
	phase_changed.emit(2)


# ------------------------------------------------------------------ getting hit

func is_invulnerable() -> bool:
	if _kneeling:
		return false
	if state == State.ATTACK and _move.get("name", "") == "Frenzy":
		return true
	return super.is_invulnerable()


## A boss's hit reactions: it flinches from light hits (not mid-heavy or mid-skill, and not
## a third time in a row), breaks when its poise runs out, and never takes rally.
func take_hit(hitbox: Hitbox, hurt: Hurtbox) -> bool:
	if not _awake and ai_enabled:
		_wake()
	if is_invulnerable():
		return false
	if hitbox.token != 0 and hitbox.token == _last_hit_token:
		return false
	_last_hit_token = hitbox.token
	var damage := hitbox.damage * hurt.damage_multiplier
	var poise_damage := hitbox.poise_damage * hurt.damage_multiplier
	if net_puppet:
		# a replica: show the hit, and let the host's Hunter take it
		_flash()
		Sfx.play(&"player_hurt", self, -3.0)
		net.forward_hit(damage, poise_damage, hitbox.stagger, hitbox.token, hitbox.global_position, String(hitbox.source.name) if hitbox.source else "")
		return true
	_apply_hit(damage, poise_damage, hitbox.stagger, hitbox.global_position, hitbox.source)
	return true


## (Host) a hit a client's knight landed on its replica.
func net_hit(damage: float, poise_damage: float, stagger: int, token: int, from: Vector3, source: Node) -> void:
	if state == State.DEAD or is_invulnerable() or (token != 0 and token == _last_hit_token):
		return
	_last_hit_token = token
	_apply_hit(damage, poise_damage, stagger, from, source)


func _apply_hit(raw_damage: float, poise_damage: float, stagger: int, from: Vector3, source: Node) -> void:
	var damage := minf(raw_damage, health)
	if source is Player:
		_threat[source] = float(_threat.get(source, 0.0)) + damage
	health -= damage
	health_changed.emit(health, max_health)
	var away := global_position - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else -_facing()
	_flash()
	Sfx.play(&"player_hurt", self, -3.0)
	Fx.burst(get_tree().current_scene, global_position + Vector3(0, 1.2, 0) - away * 0.2, &"blood", away + Vector3.UP)
	Game.hit_stop(0.05)
	Game.shake(0.12)
	if health <= 0.0:
		_die()
		return
	if phase == 1 and health <= max_health * phase_two_at:
		_phase_pending = true
	if _kneeling:
		return
	poise -= poise_damage
	_poise_wait = poise_regen_delay
	if poise <= 0.0:
		_break_poise()
		return
	var armoured := state == State.ATTACK and (float(_move.cost) >= 20.0 or _move.has("skill"))
	if stagger >= 1 and not armoured:
		while not _flinches.is_empty() and _clock - _flinches[0] > flinch_window:
			_flinches.pop_front()
		if _flinches.size() >= 2:
			_flinches.clear()
			_combo_left = 0
			_dodge_away()  # shrugs off the third and gets out
		else:
			_flinches.append(_clock)
			_combo_left = 0
			_knockback = away * 2.0
			sword_hitbox.active = false
			_fit_hitbox(1.0)
			_stagger(flinch_time, &"Hit")


func _tick_poise(delta: float) -> void:
	if state == State.STAGGER and _kneeling:
		return
	_poise_wait -= delta
	if _poise_wait <= 0.0:
		poise = minf(poise + poise_regen * delta, max_poise)


## True while the current move can be parried by a gunshot: an attack's windup, or a drink.
func in_parry_window() -> bool:
	if state == State.DRINK:
		return true
	if state != State.ATTACK or _move.get("no_hit", false):
		return false
	return state_time - _charge < float(_move.windup)


## Shot by the player. In a parry window, from close enough, it's knocked to its knee.
func on_shot(_shooter: Node3D, distance: float) -> void:
	if net_puppet:
		net.forward_shot(distance)  # the host decides whether it parried
		return
	if state == State.DEAD or distance > parry_range or not in_parry_window():
		return
	Sfx.play(&"parry", self, 2.0, 0.0)
	Game.hit_stop(0.15)
	Fx.burst(get_tree().current_scene, get_lock_point(), &"crit", Vector3.UP)
	_break_poise()
	parried.emit()


## Poise gone: it drops to one knee, open to a critical hit.
func _break_poise() -> void:
	poise = max_poise
	_kneeling = true
	_crit_taken = false
	_in_critical = false
	_combo_left = 0
	_buffered = &""
	_knockback = Vector3.ZERO
	sword_hitbox.active = false
	_fit_hitbox(1.0)
	_stagger(kneel_total, &"Kneel")
	Sfx.play(&"poise_break", self, -2.0)
	Game.shake(0.35)
	poise_broken.emit()


func _state_stagger(delta: float) -> void:
	if not _kneeling:
		super._state_stagger(delta)
		return
	velocity.x = 0.0
	velocity.z = 0.0
	if _in_critical:
		anim.speed_scale = 0.0  # held on its knee while the critical hit plays out
		return
	_sync(&"Kneel", [0.3, kneel_hold, kneel_total], [0.3, 2.0, KNEEL_LENGTH])
	if state_time >= kneel_total:
		_kneeling = false
		_enter(State.MOVE)


func crit_open() -> bool:
	return _kneeling and not _crit_taken and state_time >= 0.3 and state_time <= kneel_hold


func get_crit_point() -> Vector3:
	return global_position + _facing() * crit_distance


func begin_critical() -> void:
	_crit_taken = true
	_in_critical = true
	if net_puppet:
		net.forward_critical(&"begin")
	elif net:
		net.broadcast_critical(true)


func receive_critical(damage: float) -> void:
	if state == State.DEAD:
		return
	if net_puppet:
		_flash()
		Sfx.play(&"player_hurt", self, 2.0)
		net.forward_critical(&"damage", damage)
		return
	health = maxf(health - damage, 0.0)
	health_changed.emit(health, max_health)
	_flash()
	Sfx.play(&"player_hurt", self, 2.0)
	if health <= 0.0:
		_die()
	elif phase == 1 and health <= max_health * phase_two_at:
		_phase_pending = true


## The critical hit is over: it gets back up.
func end_critical() -> void:
	_release_critical()
	if net_puppet:
		net.forward_critical(&"end")
	elif net:
		net.broadcast_critical(false)


func _release_critical() -> void:
	_in_critical = false
	if _kneeling:
		state_time = maxf(state_time, kneel_hold)


# ------------------------------------------------------------------ online (see docs/online.md)

## A replica of the host's Hunter: no AI here; its blows still land on this machine's knight.
func make_puppet(hits_players := true) -> void:
	super.make_puppet(hits_players)
	ai_enabled = false


func net_awaken() -> void:
	if not _awake:
		_awake = true
		Sfx.play(&"transform", self, -2.0)
		awakened.emit()


func net_phase(n: int) -> void:
	if n == phase:
		return
	phase = n
	_visor_colour = Color(1.0, 0.3, 0.12)
	_visor_energy = 1.6
	phase_changed.emit(n)


func net_critical(begin: bool) -> void:
	if begin:
		_crit_taken = true
		_in_critical = true
	else:
		_release_critical()


func _flash() -> void:
	if _flash_tween:
		_flash_tween.kill()
	_flash_mat.albedo_color.a = 0.6
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_mat, "albedo_color:a", 0.0, 0.15)


func _die() -> void:
	if state == State.DEAD:
		return
	_kneeling = false
	_in_critical = false
	super._die()
	remove_from_group("lock_target")
	hurtbox.set_deferred("monitorable", false)
	_visor_light.light_energy = 0.0
	_visor_mat.albedo_color = Color(0.15, 0.05, 0.04)
