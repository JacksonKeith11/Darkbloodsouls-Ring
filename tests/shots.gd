extends Node
## Renders screenshots of the main moves (needs a display, not --headless):
##   godot --fixed-fps 60 res://tests/shots.tscn -- OUT_DIR
var out := "user://"
var p: Player
var g: Golem


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	p = main.get_node("Player")
	g = main.get_node("Golem")
	g.ai_enabled = false
	await _f(30)
	await _shot("01_start")

	_place(3.4, 1.0)
	p.toggle_lock()
	g._awaken()
	await _f(60)
	g.start_attack(&"Slam")
	await _f(int(34 / 30.0 * 60))
	await _shot("02_slam_windup")

	_place(2.6, 0.0)
	await _f(30)
	Input.action_press("block")
	await _f(20)
	g.start_attack(&"Sweep")
	await _f(int(40 / 30.0 * 60))
	await _shot("03_block_sweep")
	Input.action_release("block")
	await _f(60)

	_place(3.0, 1.0)
	await _f(30)
	Input.action_press("move_right")
	p.request(&"roll")
	await _f(12)
	Input.action_release("move_right")
	await _shot("04_roll")
	await _f(40)

	_place(2.0, 0.0)
	await _f(20)
	Input.action_press("heavy_attack")
	p.request(&"heavy")
	await _f(40)
	await _shot("05_heavy_charge")
	Input.action_release("heavy_attack")
	await _f(80)

	# break its poise, then the critical hit
	_place(2.0, 0.0)
	for i in 3:
		p.stamina = p.max_stamina
		p.request(&"heavy")
		await _f(80)
	await _f(30)
	await _shot("06_poise_broken")
	p.request(&"attack")
	await _f(int(0.45 * 60))
	await _shot("07_critical")
	await _f(140)

	_place(5.0, -1.0)
	p.health = 50.0
	p.request(&"drink")
	await _f(40)
	await _shot("08_drink")
	get_tree().quit()


func _place(dist: float, side: float) -> void:
	g.anim.play(&"Idle", 0.0)
	g._enter(Golem.State.RECOVER)
	g._recover_for = 999.0
	g.rotation.y = PI
	var right := Vector3(-g._forward().z, 0, g._forward().x)
	p.global_position = g.global_position + g._forward() * dist + right * side
	p.model.rotation.y = atan2(g._forward().x, g._forward().z)
	p.reset_physics_interpolation()


func _f(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + shot_name + ".png")
	print("saved ", shot_name)
