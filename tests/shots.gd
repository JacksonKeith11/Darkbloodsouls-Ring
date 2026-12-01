extends Node
## Renders screenshots (needs a display, not --headless):
##   godot --fixed-fps 60 res://tests/shots.tscn -- OUT_DIR
## The menus (title, settings, controls, boss select, loadout, pause), weapon trails, the whip's cord, hit
## sparks, strafing, rally, the critical hit, and the HUD's quick items (flasks and bullets, and holstered).
var out := "user://"
var p: Player
var g: Golem
var main: Node3D
var menus: Node


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	Game.skip_title = false
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	p = main.get_node("Player")
	g = main.get_node("Golem")
	menus = main.get_node("Menus")
	await _f(90)
	await _shot("01_title")
	menus.show_screen(&"settings")
	await _f(5)
	await _shot("02_settings")
	menus.show_screen(&"controls")
	await _f(5)
	await _shot("03_controls")
	menus.back()
	menus.back()
	menus.start_pressed.emit()
	await _f(20)
	await _shot("04_boss_select")
	menus._choose_boss(0)  # the golem, already in the arena: straight to the loadout
	await _f(20)
	await _shot("05_loadout")
	menus._choose_weapon(1)
	g.ai_enabled = false
	await _f(30)

	# trail on a sword slash
	_place(2.6, 1.4)
	await _f(30)
	p._set_form(0)
	p.request(&"heavy")
	await _f(int((0.45 + 0.12) * 60))
	await _shot("06_trail_sparks")
	await _f(80)

	# whip mid-lash
	_place(3.4, 1.8)
	p.equip(&"threaded_cane")
	p._set_form(1)
	await _f(30)
	p.request(&"attack")
	await _f(int(0.32 * 60))
	await _shot("07_whip_lash")
	await _f(70)

	# strafing while locked on
	_place(4.5, 0.0)
	p.equip(&"hunter_axe")
	p._set_form(1)
	p.toggle_lock()
	Input.action_press("move_left")
	await _f(40)
	await _shot("08_strafe")
	Input.action_release("move_left")
	p.toggle_lock()
	await _f(30)

	# rally then the critical hit
	_place(2.0, 0.0)
	p.equip(&"holy_sword")
	p._set_form(1)
	p.health = 60.0
	p.rally = 40.0
	p._rally_wait = 99.0
	p.health_changed.emit(p.health, p.max_health)
	p.rally_changed.emit(p.rally)
	for i in 2:
		p.stamina = p.max_stamina
		p.request(&"heavy")
		await _f(100)
	await _f(40)
	p.request(&"attack")
	await _f(int(0.47 * 60))
	await _shot("09_critical")
	await _f(60)
	# the quick items, part used: two flasks of four, thirteen bullets; then holstered by the greatsword
	_place(4.0, 1.0)
	p.equip(&"holy_sword")
	p.flasks = 2
	p.flasks_changed.emit(2)
	p.bullets = 13
	p.bullets_changed.emit(13)
	await _f(40)
	await _shot("10_hud")
	p._set_form(1)
	await _f(30)
	await _shot("11_hud_holstered")
	main.pause()
	await _f(20)
	await _shot("12_pause")
	get_tree().paused = false
	get_tree().quit()


func _place(dist: float, side: float) -> void:
	g.anim.play(&"Idle", 0.0)
	g._enter(Golem.State.RECOVER)
	g._recover_for = 999.0
	g.rotation.y = PI
	g.health = g.max_health
	g.poise = g.max_poise
	p.health = p.max_health
	p.rally = 0.0
	p.rally_changed.emit(0.0)
	p.health_changed.emit(p.health, p.max_health)
	p.stamina = p.max_stamina
	p._enter(Player.State.MOVE)
	var right := Vector3(-g._forward().z, 0, g._forward().x)
	p.global_position = g.global_position + g._forward() * dist + right * side
	p.model.rotation.y = atan2(g._forward().x, g._forward().z)
	p.camera_rig.yaw.rotation.y = p.model.rotation.y + 0.5
	p.reset_physics_interpolation()


func _f(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + shot_name + ".png")
	print("saved ", shot_name)
