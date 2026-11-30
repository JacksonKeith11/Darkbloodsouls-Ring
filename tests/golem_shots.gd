extends Node
## Screenshots of the golem's moves and phase two (needs a display, not --headless):
##   godot --fixed-fps 60 res://tests/golem_shots.tscn -- OUT_DIR
var out := "user://"
var p: Player
var g: Golem


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var main = load("res://scenes/main.tscn").instantiate()
	main.start_menus = false
	add_child(main)
	p = main.get_node("Player")
	g = main.get_node("Golem")
	g.ai_enabled = false
	p.max_health = 100000.0
	await _f(20)
	await _move(&"Stomp", 3.0, 2.5, 22)
	await _move(&"SweepBack", 3.0, -2.0, 36)
	await _move(&"Sweep", 4.0, 2.5, 29, "sweep_parry_tell")
	await _move(&"Charge", 9.0, 1.5, 30)
	await _move(&"DelayedSlam", 4.0, 2.5, 36 + 30)
	g.health = g.max_health * 0.4
	g._check_phase()
	g._enter(Golem.State.RECOVER)
	_place(5.0, 2.5)
	await _f(int(28 / 30.0 * 60 / 1.15) + 2)
	await _shot("roar_phase_two")
	await _f(120)
	await _move(&"Burst", 5.5, 2.5, 36)
	await _move(&"Burst", 6.0, 2.5, 43, "burst_release")
	get_tree().quit()


func _move(attack: StringName, dist: float, side: float, frame: int, shot_name := "") -> void:
	_place(dist, side)
	await _f(30)
	g.start_attack(attack)
	await _f(int(frame / 30.0 * 60.0 / g._speed()))
	await _shot(shot_name if shot_name != "" else String(attack).to_lower())
	await _f(120)


func _place(dist: float, side: float) -> void:
	g.anim.play(&"Idle", 0.0)
	g._enter(Golem.State.RECOVER)
	g._recover_for = 999.0
	g.rotation.y = PI
	p.health = p.max_health
	p._enter(Player.State.MOVE)
	var right := Vector3(-g._forward().z, 0, g._forward().x)
	p.global_position = g.global_position + g._forward() * dist + right * side
	p.model.rotation.y = atan2(g._forward().x, g._forward().z)
	p.camera_rig.yaw.rotation.y = p.model.rotation.y + 0.45
	p.reset_physics_interpolation()


func _f(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + shot_name + ".png")
	print("saved ", shot_name)
