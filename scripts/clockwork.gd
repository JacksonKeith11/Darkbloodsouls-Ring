class_name ClockworkKnight
extends Golem
## The Clockwork Knight, the fourth boss: a brass automaton behind a tower shield, with a long
## sword. Built on golem.gd (the attack table, frame windows, poise and kneel, parries and their
## tell, online replication); this script swaps in its own moves, boxes and sounds, and adds:
##   - the shield: while it guards (between attacks, and in the moves marked "guard"), blows from
##     in front of it are blocked: they do 15% damage, no poise damage, and an unarmoured swing
##     rebounds off it (Player.deflect). Bait its swings, or go round it.
##   - the key: a winding key turns in its back. It winds up over the fight (`tension`), and the
##     tighter it's wound the faster it moves (up to `wound_pace`). Striking the key does extra
##     damage and heavy poise damage; a poise break unwinds it.
##   - phase two (overclocked): it vents steam, winds to the limit for good, and adds a steam
##     burst all round it and a whirling spin with the sword held out.

@export_group("Winding")
## Seconds for the key to wind from slack to tight, and how much faster it moves when tight.
@export var wind_time := 45.0
@export var wound_pace := 0.3
@export_group("Shield")
## Blows from within this angle of its front are blocked while it guards.
@export var guard_angle := 65.0
@export var blocked_damage := 0.15

## 0 (slack) to 1 (wound tight). The host winds it; replicas hear it in the snapshot.
var tension := 0.0
var _key: Node3D


func _init() -> void:
	display_name = "The Clockwork Knight"
	hit_kind = &"metal"
	max_health = 1250.0
	max_poise = 130.0
	walk_speed = 2.6
	turn_rate = 2.6
	personal_space = 1.4
	recover_time = Vector2(0.5, 1.0)
	crit_distance = 1.7
	sounds = {
		&"wake": &"clock_chime", &"roar": &"steam_hiss", &"windup": &"gear_ratchet", &"charge": &"steam_hiss",
		&"whoosh": &"golem_sweep", &"step": &"golem_step", &"death": &"clock_chime", &"struck": &"metal_clank",
	}
	# frame numbers are in its actions (assets/clockwork/source/build_clockwork.py, 30 fps).
	# "guard": the shield stays up through the move.
	attacks = {
		&"Thrust": {
			"anim": &"Thrust", "range": Vector2(0.0, 4.6), "angle": 25.0, "weight": 1.0, "cooldown": 1.5, "phase": 1,
			"track_until": 18, "track_rate": 2.6, "move": Vector3(20, 28, 7.0), "guard": true,
			"windows": {&"blade": Vector2(22, 30), &"tip": Vector2(22, 30)},
			"impact": -1, "whoosh": 22, "parry": Vector2(10, 19),
			"chain": {"next": &"Sweep", "chance": [0.2, 0.45]},
		},
		&"Sweep": {
			"anim": &"Sweep", "range": Vector2(0.0, 3.8), "angle": 60.0, "weight": 0.9, "cooldown": 1.5, "phase": 1,
			"track_until": 20, "track_rate": 2.6,
			"windows": {&"blade": Vector2(26, 34), &"tip": Vector2(26, 34)},
			"impact": -1, "whoosh": 25, "parry": Vector2(14, 23),
			"chain": {"next": &"Thrust", "chance": [0.15, 0.35]},
		},
		&"Bash": {
			"anim": &"Bash", "range": Vector2(0.0, 2.8), "angle": 50.0, "weight": 0.6, "cooldown": 4.0, "phase": 1,
			"track_until": 8, "track_rate": 3.0, "move": Vector3(11, 16, 5.0), "guard": true,
			"windows": {&"bash": Vector2(13, 18)},
			"impact": -1, "whoosh": 12,
		},
		&"Triple": {
			"anim": &"Triple", "range": Vector2(0.0, 4.4), "angle": 40.0, "weight": 0.7, "cooldown": 5.0, "phase": 1,
			"track_until": 50, "track_rate": 2.2,
			"windows": {&"blade": Vector2(11, 60), &"tip": Vector2(11, 60)},  # gated to the three cuts in _attack_extra
			"impact": -1, "whoosh": 11, "parry": Vector2(44, 52),
		},
		&"Charge": {
			"anim": &"Charge", "range": Vector2(6.0, 16.0), "angle": 25.0, "weight": 1.0, "cooldown": 7.0, "phase": 1,
			"track_until": 18, "track_rate": 3.0, "move": Vector3(20, 52, 10.5), "guard": true,
			"windows": {&"ram": Vector2(20, 52), &"tip": Vector2(20, 52)},
			"impact": -1, "whoosh": 18, "steps": [20, 26, 32, 38, 44, 50], "parry": Vector2(8, 18),
		},
		&"Burst": {
			"anim": &"Burst", "range": Vector2(0.0, 5.0), "angle": 180.0, "weight": 0.6, "cooldown": 10.0, "phase": 2,
			"track_until": 20, "track_rate": 1.5,
			"windows": {&"burst": Vector2(42, 46)},
			"impact": 42, "impact_kind": &"burst", "whoosh": -1, "glow_until": 42,
		},
		&"Spin": {
			"anim": &"Spin", "range": Vector2(0.0, 4.2), "angle": 180.0, "weight": 0.6, "cooldown": 9.0, "phase": 2,
			"track_until": 14, "track_rate": 1.5,
			"windows": {&"blade": Vector2(20, 80), &"tip": Vector2(20, 80)},
			"impact": -1, "whoosh": 20,
		},
		# the phase-two overclock: vents steam; never picked by the AI
		&"Roar": {
			"anim": &"Roar", "range": Vector2(0.0, 0.0), "angle": 0.0, "weight": 0.0, "cooldown": 0.0, "phase": 2,
			"track_until": 0, "track_rate": 0.0,
			"windows": {&"roar": Vector2(30, 34)},
			"impact": 30, "impact_kind": &"roar", "whoosh": -1,
		},
	}
	# the sword bone runs along the blade (bone +Y); chest-space +Z is its front
	hitbox_defs = {
		&"blade": {"bone": "sword", "offset": Vector3(0, 1.15, 0), "radius": 0.45, "damage": 40.0, "stagger": 1, "knockback": 7.0},
		&"tip": {"bone": "sword", "offset": Vector3(0, 1.72, 0), "radius": 0.38, "damage": 40.0, "stagger": 1, "knockback": 7.0},
		&"bash": {"bone": "chest", "offset": Vector3(0, 0.0, 1.0), "radius": 0.8, "damage": 30.0, "stagger": 2, "knockback": 12.0},
		&"ram": {"bone": "chest", "offset": Vector3(0, -0.1, 0.7), "radius": 1.0, "damage": 36.0, "stagger": 2, "knockback": 12.0},
		&"burst": {"bone": "", "offset": Vector3(0, 1.0, 0), "radius": 4.6, "damage": 40.0, "stagger": 2, "knockback": 12.0},
		&"roar": {"bone": "", "offset": Vector3(0, 1.0, 0), "radius": 4.0, "damage": 4.0, "stagger": 2, "knockback": 11.0},
	}
	hurtbox_defs = [
		{"bone": "chest", "offset": Vector3(0, 0.2, 0), "radius": 0.62, "height": 1.1},
		{"bone": "spine", "offset": Vector3(0, 0.18, 0), "radius": 0.5, "height": 0.0},
		{"bone": "hips", "offset": Vector3(0, 0.1, 0), "radius": 0.55, "height": 0.0},
		{"bone": "head", "offset": Vector3(0, 0.22, 0), "radius": 0.32, "height": 0.0, "mult": 1.25},
		{"bone": "upper_arm.L", "offset": Vector3(0, 0.2, 0), "radius": 0.2, "height": 0.5},
		{"bone": "upper_arm.R", "offset": Vector3(0, 0.2, 0), "radius": 0.2, "height": 0.5},
		{"bone": "forearm.L", "offset": Vector3(0, 0.2, 0), "radius": 0.18, "height": 0.45},
		{"bone": "forearm.R", "offset": Vector3(0, 0.2, 0), "radius": 0.18, "height": 0.45},
		{"bone": "thigh.L", "offset": Vector3(0, 0.3, 0), "radius": 0.26, "height": 0.6},
		{"bone": "thigh.R", "offset": Vector3(0, 0.3, 0), "radius": 0.26, "height": 0.6},
		{"bone": "shin.L", "offset": Vector3(0, 0.3, 0), "radius": 0.22, "height": 0.6},
		{"bone": "shin.R", "offset": Vector3(0, 0.3, 0), "radius": 0.22, "height": 0.6},
		# the winding key, in its back
		{"bone": "chest", "offset": Vector3(0, 0.25, -0.55), "radius": 0.32, "height": 0.0, "tag": "key"},
	]


func _ready() -> void:
	super._ready()
	_build_key()


## The winding key: a shaft out of its back and a two-looped bow, turned by _physics_process.
func _build_key() -> void:
	var at := BoneAttachment3D.new()
	at.name = "KeyAttach"
	at.bone_name = "chest"
	skeleton.add_child(at)
	_key = Node3D.new()
	_key.name = "Key"
	_key.position = Vector3(0, 0.25, -0.42)
	at.add_child(_key)
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.72, 0.52, 0.22)
	brass.metallic = 0.8
	brass.roughness = 0.35
	var shaft := MeshInstance3D.new()
	var rod := CylinderMesh.new()
	rod.top_radius = 0.035
	rod.bottom_radius = 0.035
	rod.height = 0.3
	shaft.mesh = rod
	shaft.rotation.x = PI / 2
	shaft.position = Vector3(0, 0, -0.12)
	shaft.material_override = brass
	_key.add_child(shaft)
	for k in 2:
		var loop := MeshInstance3D.new()
		var ring := TorusMesh.new()
		ring.inner_radius = 0.08
		ring.outer_radius = 0.13
		loop.mesh = ring
		loop.position = Vector3(0.12 * (1 if k == 0 else -1), 0, -0.3)
		loop.rotation.z = PI / 2
		loop.material_override = brass
		_key.add_child(loop)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not net_puppet and state not in [State.DORMANT, State.DEAD]:
		tension = 1.0 if phase == 2 else minf(tension + delta / wind_time, 1.0)
	if _key:
		_key.rotation.z += (0.8 + 5.0 * tension) * delta * (0.0 if state == State.DEAD else 1.0)


## It moves faster the tighter it's wound.
func _speed() -> float:
	return super._speed() * (1.0 + wound_pace * tension)


# ------------------------------------------------------------------ choosing

func _weight(key: StringName, w: float, dist: float) -> float:
	if key == &"Bash" and dist < 2.2:
		w *= 5.0  # shove off anyone pressed against the shield
	if key in [&"Spin", &"Bash"] and _behind_time > 1.0:
		w *= 4.0  # someone's at its key
	if target and target.state == Player.State.DRINK and key in [&"Thrust", &"Charge"]:
		w *= 3.0
	if key == &"Charge" and dist > 8.0:
		w *= 1.5
	return w


## The three-cut combo: the blade is only live during each cut, and each cut can hit again.
func _attack_extra(_a: Dictionary, frame: float, _delta: float) -> void:
	if _current != &"Triple":
		return
	var cut := -1
	for i in TRIPLE_CUTS.size():
		if frame >= TRIPLE_CUTS[i].x and frame < TRIPLE_CUTS[i].y:
			cut = i
	for key in [&"blade", &"tip"]:
		hitboxes[key].active = cut >= 0
	if cut > _cut_done:
		_cut_done = cut
		if cut > 0:
			_attack_token += 1
			for key in [&"blade", &"tip"]:
				hitboxes[key].token = _attack_token
				hitboxes[key].rearm()
			Sfx.play(sounds.whoosh, self, 0.0, 0.05)

const TRIPLE_CUTS: Array[Vector2] = [Vector2(11, 16), Vector2(31, 36), Vector2(55, 61)]
var _cut_done := -1


func start_attack(attack_name: StringName) -> void:
	_cut_done = -1
	super.start_attack(attack_name)


func _death_motion() -> void:
	anim.play(&"Death", 0.2)
	anim.speed_scale = 1.0


# ------------------------------------------------------------------ the shield and the key

## True while the tower shield is up: between attacks, and through the moves marked "guard".
func shield_up() -> bool:
	match state:
		State.CHASE, State.RECOVER, State.DORMANT:
			return true
		State.ATTACK:
			return bool(attacks.get(_current, {}).get("guard", false))
	return false


## Is a blow from `from` coming at the shield's face?
func blocks_from(from: Vector3) -> bool:
	if not shield_up():
		return false
	var to := from - global_position
	to.y = 0.0
	return to.length() > 0.01 and _forward().angle_to(to.normalized()) < deg_to_rad(guard_angle)


func _hit_scale(hurt: Hurtbox, from: Vector3) -> Vector2:
	if hurt.get_meta("tag", &"") == &"key":
		return Vector2(1.5, 2.5)  # the key: it hurts, and it shakes the whole mechanism
	if blocks_from(from):
		return Vector2(blocked_damage, 0.0)
	return Vector2.ONE


func take_hit(hitbox: Hitbox, hurt: Hurtbox) -> bool:
	var from := hitbox.source.global_position if hitbox.source else hitbox.global_position
	var blocked: bool = hurt.get_meta("tag", &"") != &"key" and blocks_from(from)
	var landed := super.take_hit(hitbox, hurt)
	if landed and blocked:
		Sfx.play(&"metal_clank", self, 2.0, 0.1)
		Fx.burst(get_tree().current_scene, from.lerp(global_position, 0.6) + Vector3.UP * 1.6, &"sparks", Vector3.UP)
		# a swing (not a shot) that meets the shield rebounds, on the machine that swung it
		var knight := hitbox.source as Player
		if knight and hitbox == knight.sword_hitbox and not knight.net_puppet:
			knight.deflect()
	return landed


## A poise break (a parry, a heavy blow to the key) knocks the mechanism loose: it unwinds.
func _break_poise() -> void:
	super._break_poise()
	if not net_puppet and phase == 1:
		tension = 0.0
		Sfx.play(&"gear_ratchet", self, 2.0, 0.0)


func net_snapshot() -> Dictionary:
	var d := super.net_snapshot()
	d["tn"] = tension
	return d


func apply_snapshot(d: Dictionary) -> void:
	super.apply_snapshot(d)
	tension = float(d.get("tn", tension))
