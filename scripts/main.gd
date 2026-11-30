extends Node3D
## The arena: builds the ring of pillars, shows the loadout screen before the fight, and
## restarts after a death or a win.

@export var arena_radius := 22.0
@export var pillar_count := 20
## Off: skip the loadout screen and fight with the last weapon picked (used by the tests).
@export var show_loadout := true

var _can_retry := false

@onready var hud = $HUD
@onready var player: Player = $Player
@onready var golem: Golem = $Golem


func _ready() -> void:
	Engine.time_scale = 1.0
	_build_ring()
	hud.retry_ready.connect(func() -> void: _can_retry = true)
	if show_loadout:
		# hold the fight until a weapon is chosen
		player.input_enabled = false
		golem.ai_enabled = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.loadout_chosen.connect(_on_loadout_chosen)
		hud.show_loadout(Game.weapon_index)


func _on_loadout_chosen(index: int) -> void:
	Game.weapon_index = index
	player.equip(WeaponData.ORDER[index])
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	golem.ai_enabled = true
	# a beat before control returns, so the confirming press doesn't also roll or attack
	await get_tree().create_timer(0.2).timeout
	player.input_enabled = true


func _unhandled_input(event: InputEvent) -> void:
	if _can_retry and (event.is_action_pressed("attack") or event.is_action_pressed("roll")):
		get_tree().reload_current_scene()


func _build_ring() -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.3, 0.28, 0.26)
	stone.roughness = 0.95
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	# pillars
	for i in pillar_count:
		var a := TAU * i / pillar_count
		var h := rng.randf_range(3.0, 9.0) if i % 3 else rng.randf_range(1.2, 2.4)  # some broken
		var pos := Vector3(cos(a), 0, sin(a)) * (arena_radius + 1.0)
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.8, h, 1.8)
		shape.shape = box
		shape.position.y = h * 0.5
		body.add_child(shape)
		var mi := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = box.size
		mesh.material = stone
		mi.mesh = mesh
		mi.position.y = h * 0.5
		mi.rotation.y = rng.randf_range(-0.2, 0.2)
		body.add_child(mi)
		body.position = pos
		add_child(body)
	# invisible wall so nobody walks out between the pillars
	var segments := 48
	for i in segments:
		var a := TAU * (i + 0.5) / segments
		var wall := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(2.0 * PI * arena_radius / segments + 0.4, 6.0, 0.6)
		cs.shape = b
		cs.position.y = 3.0
		wall.add_child(cs)
		wall.position = Vector3(cos(a), 0, sin(a)) * (arena_radius + 0.3)
		wall.rotation.y = -a + PI / 2.0
		add_child(wall)
