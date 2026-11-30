extends Node
## Renders screenshots (needs a display, not --headless):
##   godot --fixed-fps 60 res://tests/shots.tscn -- OUT_DIR
## The loadout screen, each trick weapon in both forms mid-swing, rally on the health bar,
## and the critical hit.
var out := "user://"
var p: Player
var g: Golem
var main: Node3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	p = main.get_node("Player")
	g = main.get_node("Golem")
	await _f(30)
	await _shot("01_loadout")
	main.get_node("HUD")._choose(0)
	g.ai_enabled = false
	await _f(20)

	var n := 2
	for w in WeaponData.ORDER:
		for f in 2:
			_place(2.6, 1.6)
			p.equip(w)
			if f == 1:
				p._set_form(1)
			await _f(30)
			p.request(&"attack" if f == 0 else &"heavy")
			var m: Dictionary = p.form_data().light[0] if f == 0 else p.form_data().heavy
			await _f(int((m.windup + m.active * 0.5) * 60))
			n += 1
			await _shot("%02d_%s" % [n, p.form])
			await _f(80)

	# rally: take a hit, then the orange segment shows on the health bar
	_place(2.6, 0.0)
	p.equip(&"saw_cleaver")
	await _f(20)
	g.start_attack(&"Sweep")
	await _f(int(1.6 * 60))
	await _shot("11_rally")
	await _f(60)
	p.request(&"attack")
	await _f(30)
	await _shot("12_rally_regained")
	await _f(60)
	get_tree().quit()


func _place(dist: float, side: float) -> void:
	g.anim.play(&"Idle", 0.0)
	g._enter(Golem.State.RECOVER)
	g._recover_for = 999.0
	g.rotation.y = PI
	g.health = g.max_health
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
