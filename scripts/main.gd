extends Node3D
## The arena and the flow around the fight: title screen (the camera circles the arena)
## → boss select → loadout → fight, with a pause menu, and a retry that goes straight back
## to the loadout. The arena itself is built by arena.gd.
##
## The golem stands in main.tscn; when another boss is chosen (Game.boss_id), it's swapped
## for that boss's scene before anything binds to it. Choosing a different boss reloads the
## scene straight to the loadout.

enum Phase { TITLE, LOADOUT, FIGHT, OVER }

## Off: skip the menus and fight straight away with the last weapon picked (the tests).
@export var start_menus := true

var phase := Phase.FIGHT
var _can_retry := false

@onready var hud = $HUD
@onready var menus = $Menus
@onready var player: Player = $Player
## The boss of this fight (the Golem, or whichever BossData entry Game.boss_id names).
var boss: Node3D
var boss_id := &"golem"
@onready var camera_rig: CameraRig = $CameraRig


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	boss = _spawn_boss()
	hud.bind_boss(boss)
	hud.retry_ready.connect(func() -> void: _can_retry = true)
	player.died.connect(func() -> void: phase = Phase.OVER)
	boss.died.connect(func() -> void:
		Game.mark_felled(boss_id)
		phase = Phase.OVER)
	menus.start_pressed.connect(_to_boss_select)
	menus.boss_chosen.connect(_on_boss_chosen)
	menus.loadout_chosen.connect(_on_loadout_chosen)
	menus.resume_pressed.connect(resume)
	menus.restart_pressed.connect(_restart.bind(true))
	menus.quit_to_title_pressed.connect(_restart.bind(false))
	menus.title_requested.connect(_restart.bind(false))
	if not start_menus:
		_begin_fight()
		return
	# hold the fight until a weapon is chosen
	player.input_enabled = false
	boss.ai_enabled = false
	_set_mouse(false)
	if Game.skip_title:
		_to_loadout()
	else:
		phase = Phase.TITLE
		hud.visible = false
		camera_rig.cinematic = true
		menus.show_title()


## Swap the golem for the chosen boss, standing where it stood and facing the player.
func _spawn_boss() -> Node3D:
	var golem: Node3D = $Golem
	var id: StringName = Game.boss_id if BossData.BOSSES.has(Game.boss_id) else &"golem"
	if id == &"golem":
		return golem
	boss_id = id
	var b: Node3D = load(BossData.BOSSES[id].scene).instantiate()
	b.name = String(id).capitalize()
	b.position = golem.position
	if "target" in b:
		b.target = player
	remove_child(golem)
	golem.queue_free()
	add_child(b)
	if b is Player:
		b.model.rotation.y = PI  # knights turn their model, not their body (player.gd)
		b.reset_physics_interpolation()
	return b


func _to_boss_select() -> void:
	phase = Phase.LOADOUT
	hud.visible = false
	menus.show_boss_select(BossData.index_of(boss_id))


## Same boss: on to the loadout. Another boss: reload the arena with it, straight to the loadout.
func _on_boss_chosen(index: int) -> void:
	var id: StringName = BossData.ORDER[index]
	if id == boss_id:
		_to_loadout()
		return
	Game.boss_id = id
	Game.skip_title = true
	get_tree().paused = false
	get_tree().reload_current_scene()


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
	boss.ai_enabled = true
	player.input_enabled = true
	_set_mouse(true)


## Works after the fight has ended too, so there's a way to the title or out of the game.
func pause() -> void:
	if phase not in [Phase.FIGHT, Phase.OVER] or get_tree().paused:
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
	if event.is_action_pressed("pause") and phase in [Phase.FIGHT, Phase.OVER]:
		pause()
		get_viewport().set_input_as_handled()
	elif _can_retry and (event.is_action_pressed("attack") or event.is_action_pressed("roll")):
		_restart(true)


func _notification(what: int) -> void:
	# alt-tabbing away mid-fight pauses
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and phase in [Phase.FIGHT, Phase.OVER] and DisplayServer.get_name() != "headless":
		pause()
