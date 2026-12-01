extends Node
## Screenshots of the Hollow Executioner (needs a display, not --headless):
##   godot --fixed-fps 60 res://tests/executioner_shots.tscn -- OUT_DIR [late]
## About a minute a shot with software rendering; `late` takes only the phase-two, mark and death shots.
var out := "user://"
var p: Player
var ex: Executioner


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	Game.boss_id = &"executioner"
	var main = load("res://scenes/main.tscn").instantiate()
	main.start_menus = false
	add_child(main)
	p = main.player
	ex = main.boss
	ex.ai_enabled = false
	p.max_health = 100000.0
	await _f(20)
	if not "late" in args:
		await _phase_one()
	ex.phase = 2
	await _move(&"ChainSpin", 9.0, 2.0, 60, "chain_spin")
	await _move(&"ChainSpin", 10.0, 0.0, 95, "chain_spin_wide")
	ex.phase = 1
	p.set_marked(true)
	_place(4.0, 2.0)
	await _f(40)
	await _shot("marked")
	p.set_marked(false)
	ex.health = 1.0
	ex._die()
	await _f(int(50 / 30.0 * 60.0))
	await _shot("death")
	Game.boss_id = &"golem"
	get_tree().quit()


func _phase_one() -> void:
	_place(5.0, 1.5)
	await _f(30)
	await _shot("idle")
	await _move(&"Overhead", 4.0, 2.0, 34, "overhead_parry_tell")
	await _move(&"Overhead", 3.5, 2.5, 45, "overhead_impact")
	await _move(&"Feint", 4.0, 2.0, 40, "feint_hold")
	await _move(&"Feint", 3.5, 2.5, 52, "feint_sweep")
	await _move(&"Sweep", 3.5, 2.5, 38)
	await _move(&"Kick", 3.0, 2.0, 14)
	ex._break_poise()
	_place(4.0, 2.0, false)
	await _f(int(40 / 30.0 * 60.0))
	await _shot("kneel")
	await _f(200)


func _move(attack: StringName, dist: float, side: float, frame: int, shot_name := "") -> void:
	_place(dist, side)
	await _f(30)
	ex.start_attack(attack)
	await _f(int(frame / 30.0 * 60.0 / ex._speed()))
	await _shot(shot_name if shot_name != "" else String(attack).to_lower())
	await _f(150)


func _place(dist: float, side: float, reset_boss := true) -> void:
	if reset_boss:
		ex.anim.play(&"Idle", 0.0)
		ex._enter(Golem.State.RECOVER)
		ex._recover_for = 999.0
		ex.rotation.y = PI
	p.health = p.max_health
	p._enter(Player.State.MOVE)
	var right := Vector3(-ex._forward().z, 0, ex._forward().x)
	p.global_position = ex.global_position + ex._forward() * dist + right * side
	p.model.rotation.y = atan2(ex._forward().x, ex._forward().z)
	p.camera_rig.yaw.rotation.y = p.model.rotation.y + 0.45
	p.reset_physics_interpolation()


func _f(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + shot_name + ".png")
	print("saved ", shot_name)
