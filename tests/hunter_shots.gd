extends Node
## Screenshots of the boss select screen and the Fallen Hunter: its title card, a swing, the
## parry tell, the kneel, the frenzy, low health and a fight (needs a display, not --headless):
##   godot --fixed-fps 60 res://tests/hunter_shots.tscn -- OUT_DIR
var out := "user://"
var p: Player
var h: Hunter
var main: Node3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	Game.boss_id = &"hunter"
	Game.skip_title = false
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _f(60)
	main.menus.start_pressed.emit()
	await _f(10)
	await _shot("01_boss_select")
	main.menus._choose_boss(1)
	await _f(5)
	main.menus._choose_weapon(1)
	await _f(30)
	p = main.player
	h = main.get_node("Hunter")
	h.ai_enabled = false
	p.max_health = 100000.0
	_place(3.2, 0.9)
	h._wake()
	await _f(50)
	await _shot("02_face_off")
	_place(1.6, 0.9)
	h.request(&"attack")
	await _f(12)
	await _shot("03_swing")
	await _f(60)
	_place(2.4, 1.0)
	h._hold_heavy_until = h._clock + 1.0
	h.request(&"heavy")
	await _f(30)
	await _shot("03b_parry_tell")
	await _f(90)
	_place(2.0, 1.0)
	h.poise = 1.0
	h._poise_wait = 10.0
	p.request(&"attack")
	await _f(50)
	await _shot("04_kneel")
	await _f(150)
	_place(3.0, 1.2)
	h.health = h.max_health * 0.45
	h._phase_pending = true
	h.ai_enabled = true
	await _f(26)
	h.ai_enabled = false
	await _shot("05_frenzy")
	await _f(60)
	h.ai_enabled = true
	_place(2.6, 1.0)
	await _f(150)
	await _shot("06_fight")
	h.ai_enabled = false
	_place(2.8, 1.0)
	p.max_health = 100.0
	p.health = 22.0
	p.health_changed.emit(p.health, p.max_health)
	for i in 3:
		h.health -= 40.0
		h.health_changed.emit(h.health, h.max_health)
	await _f(20)
	await _shot("07_low_health")
	get_tree().quit()


## The player `dist` in front of the Hunter, `side` to its right, the camera looking past the
## player's shoulder at it.
func _place(dist: float, side: float) -> void:
	h._enter(Player.State.MOVE)
	p._enter(Player.State.MOVE)
	h.global_position = Vector3(0, 0, -4)
	h.model.rotation.y = PI
	p.health = p.max_health
	p.global_position = Vector3(side, 0, -4 + dist)
	var to := h.global_position - p.global_position
	p.model.rotation.y = atan2(-to.x, -to.z)
	p.camera_rig.yaw.rotation.y = p.model.rotation.y - 0.35
	h.reset_physics_interpolation()
	p.reset_physics_interpolation()


func _f(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + shot_name + ".png")
	print("saved ", shot_name)
