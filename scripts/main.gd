extends Node3D
## The arena and the flow around the fight: title screen (the camera circles the arena)
## → loadout → fight, with a pause menu, and a retry that goes straight back to the
## loadout. Also builds the ring of pillars.

enum Phase { TITLE, LOADOUT, FIGHT, OVER }

@export var arena_radius := 22.0
@export var pillar_count := 20
## Off: skip the menus and fight straight away with the last weapon picked (the tests).
@export var start_menus := true

var phase := Phase.FIGHT
var _can_retry := false

@onready var hud = $HUD
@onready var menus = $Menus
@onready var player: Player = $Player
@onready var golem: Golem = $Golem
@onready var camera_rig: CameraRig = $CameraRig


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	_build_ring()
	hud.retry_ready.connect(func() -> void: _can_retry = true)
	player.died.connect(func() -> void: phase = Phase.OVER)
	golem.died.connect(func() -> void: phase = Phase.OVER)
	menus.start_pressed.connect(_to_loadout)
	menus.loadout_chosen.connect(_on_loadout_chosen)
	menus.resume_pressed.connect(resume)
	menus.restart_pressed.connect(_restart.bind(true))
	menus.quit_to_title_pressed.connect(_restart.bind(false))
	if not start_menus:
		_begin_fight()
		return
	# hold the fight until a weapon is chosen
	player.input_enabled = false
	golem.ai_enabled = false
	_set_mouse(false)
	if Game.skip_title:
		_to_loadout()
	else:
		phase = Phase.TITLE
		hud.visible = false
		camera_rig.cinematic = true
		menus.show_title()


func _to_loadout() -> void:
	phase = Phase.LOADOUT
	hud.visible = false
	menus.show_loadout(Game.weapon_index)


func _on_loadout_chosen(index: int) -> void:
	Game.weapon_index = index
	Game.skip_title = true
	player.equip(WeaponData.ORDER[index])
	_begin_fight()
	# a beat before control returns, so the confirming press doesn't also roll or attack
	player.input_enabled = false
	await get_tree().create_timer(0.2).timeout
	player.input_enabled = true


func _begin_fight() -> void:
	phase = Phase.FIGHT
	hud.visible = true
	camera_rig.cinematic = false
	golem.ai_enabled = true
	player.input_enabled = true
	_set_mouse(true)


func pause() -> void:
	if phase != Phase.FIGHT or get_tree().paused:
		return
	get_tree().paused = true
	_set_mouse(false)
	menus.show_pause()


func resume() -> void:
	menus.hide_all()
	get_tree().paused = false
	_set_mouse(true)


func _restart(to_loadout: bool) -> void:
	Game.skip_title = to_loadout
	get_tree().paused = false
	get_tree().reload_current_scene()


func _set_mouse(captured: bool) -> void:
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and phase == Phase.FIGHT:
		pause()
		get_viewport().set_input_as_handled()
	elif _can_retry and (event.is_action_pressed("attack") or event.is_action_pressed("roll")):
		_restart(true)


func _notification(what: int) -> void:
	# alt-tabbing away mid-fight pauses
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and phase == Phase.FIGHT and DisplayServer.get_name() != "headless":
		pause()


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
