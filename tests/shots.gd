extends Node
## Renders a few screenshots (needs a display): godot --fixed-fps 60 res://tests/shots.tscn -- OUT_DIR
var out := "user://"
func _ready():
	var args := OS.get_cmdline_user_args()
	if args.size() > 0: out = args[0]
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	var p: Player = main.get_node("Player")
	var g: Golem = main.get_node("Golem")
	var cam: CameraRig = main.get_node("CameraRig")
	g.ai_enabled = false
	await _f(30)
	await _shot("1_start")
	p.global_position = g.global_position + g._forward() * 3.4 + Vector3(1.2, 0, 0)
	p.reset_physics_interpolation()
	p.toggle_lock()
	g._awaken()
	await _f(60)
	g.start_attack(&"Slam")
	await _f(int(34 / 30.0 * 60))
	await _shot("2_slam_windup_locked")
	await _f(int(13 / 30.0 * 60))
	await _shot("3_slam_impact")
	await _f(90)
	Game.debug_boxes = true
	Game.debug_boxes_changed.emit(true)
	g.start_attack(&"Sweep")
	await _f(int(39 / 30.0 * 60))
	await _shot("4_sweep_hitboxes")
	await _f(80)
	p.request(&"roll")
	await _f(12)
	await _shot("5_roll")
	await _f(40)
	p.request(&"attack")
	await _f(16)
	await _shot("6_attack")
	get_tree().quit()
func _f(n):
	for i in n: await get_tree().process_frame
func _shot(name):
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("saved ", name)
