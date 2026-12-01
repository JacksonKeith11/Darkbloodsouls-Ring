extends Node
## Screenshots of the knight's combo finishers, heavy follow-ups and dodge and sprint attacks,
## each at the moment its blade is live (needs a display, not --headless):
##   godot --fixed-fps 60 res://tests/moveset_shots.tscn -- OUT_DIR
## About a minute a shot with software rendering.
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
	p.equip(&"saw_cleaver")
	for key in ["light3", "heavy1", "roll_attack", "backstep_attack", "sprint_attack"]:
		await _shoot(key)
	p.equip(&"holy_sword")
	p._set_form(1)
	for key in ["light2", "heavy1", "roll_attack", "backstep_attack", "sprint_attack"]:
		await _shoot(key)
	get_tree().quit()


func _shoot(key: String) -> void:
	var m: Dictionary = p._move_from_key(key)
	g.anim.play(&"Idle", 0.0)
	g._enter(Golem.State.RECOVER)
	g._recover_for = 999.0
	var right := Vector3(-g._forward().z, 0, g._forward().x)
	p._enter(Player.State.MOVE)
	p.global_position = g.global_position + g._forward() * 3.0 + right * 0.8
	p.model.rotation.y = atan2(g._forward().x, g._forward().z)
	p.camera_rig.yaw.rotation.y = p.model.rotation.y + 1.2  # from the knight's side
	p.reset_physics_interpolation()
	await _f(30)
	p._start_attack(m)
	await _f(int((float(m.windup) + float(m.active) * 0.5) * 60.0))
	await RenderingServer.frame_post_draw
	var shot_name := "%s_%s" % [p.form, m.anim]
	get_viewport().get_texture().get_image().save_png(out + "/" + shot_name + ".png")
	print("saved ", shot_name)
	await _f(90)


func _f(n: int) -> void:
	for i in n:
		await get_tree().process_frame
