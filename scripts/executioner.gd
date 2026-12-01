class_name Executioner
extends Golem
## The Hollow Executioner, the third boss: a hulking headsman in an iron cage hood with a
## crescent axe. It's built on golem.gd (the attack table, frame windows, poise and kneel,
## parries and their tell, online replication); this script swaps in its own moves, boxes,
## sounds and death, and adds what the golem doesn't have:
##   - the feint: the same raise and pause as its overhead, then the axe whips round into a
##     sideways sweep. The parry tell (its eyes and the axe's edge flaring) comes only before
##     the real strike, so a shot at the raise does nothing. It feints more once you've shot.
##   - the chain spin (phase two): it flings the axe out on a chain and whirls it round itself
##     in widening circles, out to `chain_reach`. Roll through the axe or stay beyond it.
##   - the mark (co-op only): every `mark_every` seconds it marks its target for execution.
##     It hunts that knight, who takes `mark_damage` times the damage from it, until the mark
##     runs out or a poise break (a parry, or the others' hits) ends it.

@export_group("Chain spin")
## How far the whirling axe reaches at its widest, and how fast it goes round (radians a second).
@export var chain_reach := 8.0
@export var spin_speed := 4.2

@export_group("Mark (co-op)")
@export var mark_every := 16.0
@export var mark_time := 12.0
@export var mark_damage := 1.5

## The knight marked for execution (co-op), or null.
var marked: Player
var _mark_left := 0.0
var _next_mark := 8.0
var _shot_at := -100.0
var _spin_radius := 0.0
var _chain_root: Node3D
var _chain: MeshInstance3D
var _thrown_axe: Node3D


func _init() -> void:
	display_name = "The Hollow Executioner"
	hit_kind = &"metal"
	max_health = 1150.0
	max_poise = 110.0
	walk_speed = 2.4
	turn_rate = 2.3
	personal_space = 1.3
	recover_time = Vector2(0.5, 1.1)
	crit_distance = 1.6
	sounds = {
		&"wake": &"exec_growl", &"roar": &"exec_growl", &"windup": &"chain_rattle", &"charge": &"exec_growl",
		&"whoosh": &"golem_sweep", &"step": &"golem_step", &"death": &"exec_growl", &"struck": &"metal_clank",
	}
	# frame numbers are in its actions (assets/executioner/source/build_executioner.py, 30 fps)
	attacks = {
		&"Overhead": {
			"anim": &"Overhead", "range": Vector2(0.0, 4.4), "angle": 35.0, "weight": 1.0, "cooldown": 1.5, "phase": 1,
			"track_until": 32, "track_rate": 2.4,
			"windows": {&"blade": Vector2(41, 47), &"haft": Vector2(41, 45), &"shockwave": Vector2(44, 47)},
			"impact": 44, "impact_kind": &"slam", "whoosh": 40, "parry": Vector2(26, 38),
			"chain": {"next": &"Sweep", "chance": [0.25, 0.5]},
		},
		&"DelayedOverhead": {
			"anim": &"Overhead", "range": Vector2(0.0, 4.4), "angle": 35.0, "weight": 0.4, "cooldown": 6.0, "phase": 1,
			"track_until": 33, "track_rate": 2.0, "hold": Vector2(33, 0.75),
			"windows": {&"blade": Vector2(41, 47), &"haft": Vector2(41, 45), &"shockwave": Vector2(44, 47)},
			"impact": 44, "impact_kind": &"slam", "whoosh": 40, "parry": Vector2(33.5, 39),
		},
		&"Feint": {
			"anim": &"Feint", "range": Vector2(0.0, 4.2), "angle": 40.0, "weight": 0.55, "cooldown": 4.0, "phase": 1,
			"track_until": 44, "track_rate": 2.2,
			"windows": {&"blade": Vector2(50, 58), &"haft": Vector2(50, 56)},
			"impact": -1, "whoosh": 48, "parry": Vector2(44, 50),
		},
		&"Sweep": {
			"anim": &"Sweep", "range": Vector2(0.0, 4.4), "angle": 60.0, "weight": 0.9, "cooldown": 1.5, "phase": 1,
			"track_until": 26, "track_rate": 2.6,
			"windows": {&"blade": Vector2(33, 43), &"haft": Vector2(33, 43)},
			"impact": -1, "whoosh": 33, "parry": Vector2(22, 32),
			"chain": {"next": &"Overhead", "chance": [0.15, 0.4]},
		},
		&"Kick": {
			"anim": &"Kick", "range": Vector2(0.0, 2.3), "angle": 50.0, "weight": 0.5, "cooldown": 4.0, "phase": 1,
			"track_until": 6, "track_rate": 3.0,
			"windows": {&"kick": Vector2(12, 17)},
			"impact": -1, "whoosh": 11, "chain": {"next": &"Overhead", "chance": [0.4, 0.6]},
		},
		&"ChainSpin": {
			"anim": &"ChainSpin", "range": Vector2(0.0, 8.0), "angle": 180.0, "weight": 0.8, "cooldown": 10.0, "phase": 2,
			"track_until": 10, "track_rate": 2.0,
			"windows": {&"orbit": Vector2(22, 108)},
			"impact": -1, "whoosh": 20,
		},
		# the phase-two transition: drives the chain's stake into the floor and roars; never picked
		&"Roar": {
			"anim": &"Roar", "range": Vector2(0.0, 0.0), "angle": 0.0, "weight": 0.0, "cooldown": 0.0, "phase": 2,
			"track_until": 0, "track_rate": 0.0,
			"windows": {&"roar": Vector2(30, 34)},
			"impact": 30, "impact_kind": &"roar", "whoosh": -1,
		},
	}
	# the axe bone runs along the haft (bone +Y), the blade at its far end
	hitbox_defs = {
		&"blade": {"bone": "axe", "offset": Vector3(0, 1.7, 0), "radius": 0.55, "damage": 46.0, "stagger": 2, "knockback": 8.0},
		&"haft": {"bone": "axe", "offset": Vector3(0, 0.95, 0), "radius": 0.25, "damage": 30.0, "stagger": 1, "knockback": 5.0},
		&"shockwave": {"bone": "", "offset": Vector3(0, 0.4, -2.6), "radius": 1.6, "damage": 22.0, "stagger": 1, "knockback": 6.0},
		&"kick": {"bone": "foot.R", "offset": Vector3(0, 0.15, 0), "radius": 0.55, "damage": 24.0, "stagger": 2, "knockback": 11.0},
		&"orbit": {"bone": "", "offset": Vector3(0, 1.3, -3.0), "radius": 0.8, "damage": 40.0, "stagger": 2, "knockback": 10.0},
		&"roar": {"bone": "", "offset": Vector3(0, 1.0, 0), "radius": 4.0, "damage": 4.0, "stagger": 2, "knockback": 11.0},
	}
	hurtbox_defs = [  # a little wider than the body (the pauldrons, the apron): it should be easy to hit
		{"bone": "chest", "offset": Vector3(0, 0.25, 0), "radius": 0.72, "height": 1.5},
		{"bone": "spine", "offset": Vector3(0, 0.2, 0), "radius": 0.6, "height": 0.0},
		{"bone": "hips", "offset": Vector3(0, 0.1, 0), "radius": 0.65, "height": 0.0},
		{"bone": "head", "offset": Vector3(0, 0.22, 0), "radius": 0.36, "height": 0.0, "mult": 1.25},
		{"bone": "upper_arm.L", "offset": Vector3(0, 0.27, 0), "radius": 0.22, "height": 0.6},
		{"bone": "upper_arm.R", "offset": Vector3(0, 0.27, 0), "radius": 0.22, "height": 0.6},
		{"bone": "forearm.L", "offset": Vector3(0, 0.25, 0), "radius": 0.2, "height": 0.55},
		{"bone": "forearm.R", "offset": Vector3(0, 0.25, 0), "radius": 0.2, "height": 0.55},
		{"bone": "thigh.L", "offset": Vector3(0, 0.35, 0), "radius": 0.3, "height": 0.75},
		{"bone": "thigh.R", "offset": Vector3(0, 0.35, 0), "radius": 0.3, "height": 0.75},
		{"bone": "shin.L", "offset": Vector3(0, 0.35, 0), "radius": 0.26, "height": 0.7},
		{"bone": "shin.R", "offset": Vector3(0, 0.35, 0), "radius": 0.26, "height": 0.7},
	]


func _ready() -> void:
	super._ready()
	_build_chain()


## The thrown axe and its chain for the spin (the axe in its hand is hidden meanwhile).
func _build_chain() -> void:
	_chain_root = Node3D.new()
	_chain_root.name = "ChainSpin"
	add_child(_chain_root)
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.22, 0.22, 0.25)
	iron.metallic = 0.7
	iron.roughness = 0.4
	_chain = MeshInstance3D.new()
	var links := CylinderMesh.new()
	links.top_radius = 0.035
	links.bottom_radius = 0.035
	links.height = 1.0
	links.radial_segments = 6
	_chain.mesh = links
	_chain.material_override = iron
	_chain_root.add_child(_chain)
	_thrown_axe = Node3D.new()
	_chain_root.add_child(_thrown_axe)
	var head := MeshInstance3D.new()
	var blade := BoxMesh.new()
	blade.size = Vector3(0.9, 0.08, 0.6)
	head.mesh = blade
	head.material_override = iron
	_thrown_axe.add_child(head)
	var edge := MeshInstance3D.new()
	var strip := BoxMesh.new()
	strip.size = Vector3(0.95, 0.09, 0.06)
	edge.mesh = strip
	edge.position = Vector3(0, 0, -0.32)
	var ember := StandardMaterial3D.new()
	ember.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ember.albedo_color = Color(1.0, 0.45, 0.12)
	edge.material_override = ember
	_thrown_axe.add_child(edge)
	_chain_root.visible = false


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if state != State.ATTACK or _current != &"ChainSpin":
		_chain_root.visible = false
	if ai_enabled and state not in [State.DORMANT, State.DEAD]:
		_tick_mark(delta)


# ------------------------------------------------------------------ choosing and moving

func _weight(key: StringName, w: float, dist: float) -> float:
	if key == &"Kick" and dist < 2.0:
		w *= 6.0  # don't stand on its toes
	if key == &"DelayedOverhead" and recent_rolls() >= 2:
		w *= 4.0  # catch panic rolls
	if key == &"Feint" and _clock - _shot_at < 6.0:
		w *= 4.0  # it has seen you reach for the gun
	if target and target.state == Player.State.DRINK and key in [&"Overhead", &"Sweep"]:
		w *= 3.0  # punish healing
	if key == &"ChainSpin" and dist > 4.0:
		w *= 2.0
	return w


## The chain spin: the body turns, and the axe on its chain swings out in widening circles.
func _attack_extra(_a: Dictionary, frame: float, delta: float) -> void:
	if _current != &"ChainSpin":
		return
	var spinning := frame >= 20.0 and frame < 110.0
	_chain_root.visible = spinning
	if not spinning:
		return
	_spin_radius = lerpf(2.2, chain_reach, clampf((frame - 20.0) / 70.0, 0.0, 1.0))
	rotation.y += spin_speed * _speed() * delta
	var at := Vector3(0, 1.3, -_spin_radius)
	hitboxes[&"orbit"].position = at
	_thrown_axe.position = at
	var hands := Vector3(0, 1.9, -0.5)
	_chain.position = (hands + at) * 0.5
	(_chain.mesh as CylinderMesh).height = hands.distance_to(at)
	_chain.basis = Basis(Quaternion(Vector3.UP, (at - hands).normalized()))


func _death_motion() -> void:
	anim.play(&"Death", 0.2)  # topples forward and stays down
	anim.speed_scale = 1.0


# ------------------------------------------------------------------ parries

func on_shot(shooter: Node3D, distance: float) -> void:
	if not net_puppet:
		_shot_at = _clock  # it remembers being shot at, and feints more
	super.on_shot(shooter, distance)


# ------------------------------------------------------------------ the mark (co-op)

func _tick_mark(delta: float) -> void:
	if marked:
		_mark_left -= delta
		if _mark_left <= 0.0 or not is_instance_valid(marked) or not marked.is_alive():
			_set_mark(null)
	elif players.size() > 1 and target and target.is_alive():
		_next_mark -= delta
		if _next_mark <= 0.0:
			_next_mark = mark_every
			_set_mark(target)


func _set_mark(k: Player) -> void:
	if marked and is_instance_valid(marked):
		marked.set_marked(false)
	marked = k
	if k:
		k.set_marked(true, mark_damage)
		_mark_left = mark_time
		Sfx.play(&"exec_growl", self, 0.0, 0.0)
		set_target(k)
	net_event.emit(&"mark", String(k.name) if k else "")


## While a knight is marked, it's the only one it goes after.
func _pick_target(delta: float) -> void:
	if marked and is_instance_valid(marked) and marked.is_alive():
		if target != marked:
			set_target(marked)
		return
	super._pick_target(delta)


## A poise break (a parry, or the party's hits) ends the mark.
func _break_poise() -> void:
	super._break_poise()
	if marked and not net_puppet:
		_set_mark(null)


func apply_net_event(kind: StringName, data: Variant) -> void:
	if kind != &"mark":
		super.apply_net_event(kind, data)  # the golem's events (a flinch)
		return
	if marked and is_instance_valid(marked):
		marked.set_marked(false)
	marked = get_parent().get_node_or_null(String(data)) as Player if String(data) != "" else null
	if marked:
		marked.set_marked(true, mark_damage)
