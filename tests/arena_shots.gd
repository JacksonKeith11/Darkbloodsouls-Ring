extends Node
## Screenshots of the arena from four angles (needs a display, not --headless):
##   godot --fixed-fps 60 res://tests/arena_shots.tscn -- OUT_DIR
func _ready():
	var out = OS.get_cmdline_user_args()[0]
	var main = load("res://scenes/main.tscn").instantiate()
	main.start_menus = false
	add_child(main)
	var p: Player = main.get_node("Player")
	var g: Golem = main.get_node("Golem")
	var rig: CameraRig = main.get_node("CameraRig")
	g.ai_enabled = false
	for i in 30: await get_tree().process_frame
	# wide view, like the title screen
	rig.cinematic = true
	rig.cinematic_center = Vector3(0, 3.0, 0)
	rig.yaw.rotation.y = 0.6
	for i in 200: await get_tree().process_frame
	await _shot(out, "a_wide")
	rig.cinematic = false
	# gameplay view behind the player
	p.global_position = Vector3(0, 0, 9)
	p.reset_physics_interpolation()
	rig.yaw.rotation.y = 0.0
	rig.pitch.rotation.x = deg_to_rad(-12)
	for i in 60: await get_tree().process_frame
	await _shot(out, "b_play")
	# lower angle toward the braziers and columns
	p.global_position = Vector3(10, 0, -10)
	p.reset_physics_interpolation()
	rig.yaw.rotation.y = deg_to_rad(-135)
	rig.pitch.rotation.x = deg_to_rad(2)
	for i in 60: await get_tree().process_frame
	await _shot(out, "c_low")
	# looking down at the floor medallion
	rig.cinematic = true
	rig.cinematic_center = Vector3(0, 12, 6)
	rig.pitch.rotation.x = deg_to_rad(-60)
	for i in 120: await get_tree().process_frame
	await _shot(out, "d_top")
	get_tree().quit()
func _shot(out, n):
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + n + ".png")
	print("saved ", n)
