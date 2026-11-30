extends Node
## Headless combat checks. Run from the project folder:
##   godot --headless --fixed-fps 60 res://tests/combat_test.tscn
## Exits with the number of failures (0 = all passed).

var main: Node3D
var player: Player
var golem: Golem
var failures := 0


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.start_menus = false
	add_child(main)
	player = main.get_node("Player")
	golem = main.get_node("Golem")
	golem.ai_enabled = false
	await _frames(5)

	_check(golem.hurtboxes.size() == 9 and golem.hitboxes.size() == 5, "golem builds 9 hurtboxes and 5 hitboxes")
	var missing := []
	for a in ["Idle", "Run", "Roll", "Backstep", "Light1", "Light2", "Heavy", "Drink", "Hit", "Knockdown", "Death",
			"Critical", "Thrust", "Lash", "Spin", "Transform", "TwoH_Idle", "TwoH_Run", "TwoH_Slash", "TwoH_Sweep", "TwoH_Heavy"]:
		if not player.anim.has_animation(a):
			missing.append(a)
	_check(missing.is_empty(), "knight has all 21 animations %s" % ("" if missing.is_empty() else str(missing)))
	_check(player._meshes.size() == 8, "all 8 weapon forms are loaded (%d)" % player._meshes.size())

	player.toggle_lock()
	_check(player.lock_target == golem, "lock-on picks the golem")
	player.toggle_lock()

	# --- getting hit and dodging
	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(2.2)
	_check(player.health < player.max_health, "the slam hits a player standing in front (hp %d)" % player.health)

	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(44.0 / 30.0 - 0.06)
	await _roll_forward()
	await _seconds(1.0)
	_check(player.health == player.max_health, "a well-timed roll avoids the slam (hp %d)" % player.health)

	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(0.7)
	await _roll_forward()
	await _seconds(1.6)
	_check(player.health < player.max_health, "rolling too early still gets hit (hp %d)" % player.health)

	await _reset(2.6)
	golem.start_attack(&"Sweep")
	await _seconds(1.8)
	_check(player.health < player.max_health, "the sweep hits (hp %d)" % player.health)

	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(2.4)
	_check(player.health >= player.max_health - 42.0, "fist + shockwave count as one hit (hp %d)" % player.health)

	await _reset(3.0)
	var start := player.global_position
	player.request(&"roll")
	await _frames(2)
	_check(player.state == Player.State.BACKSTEP, "roll with no stick input backsteps")
	await _seconds(0.5)
	_check((player.global_position - start).dot(golem._forward()) > 1.2, "the backstep moves away")

	# --- every weapon form lands its light attack from close range
	for w in WeaponData.ORDER:
		for f in 2:
			await _reset(2.0, w, f)
			player.request(&"attack")
			await _seconds(1.0)
			var form := player.form
			_check(golem.health < golem.max_health, "%s light attack hits (%.0f)" % [form, golem.max_health - golem.health])

	# --- transforming
	await _reset(5.0, &"saw_cleaver")
	_check(not player.form_data().two_handed and player._meshes["cleaver"].visible, "the saw cleaver starts folded")
	player.request(&"transform")
	await _frames(2)
	_check(player.state == Player.State.TRANSFORM, "transform from standing plays the transform")
	await _seconds(0.6)
	_check(player.form == &"cleaver_ext" and player.form_data().two_handed, "it becomes the extended cleaver")
	_check(player._meshes["cleaver_ext"].visible and not player._meshes["cleaver"].visible, "the model swaps")
	_check(player._anim_name == &"TwoH_Idle", "the two-handed form idles two-handed (%s)" % player._anim_name)
	player.request(&"transform")
	await _seconds(0.7)
	_check(player.form == &"cleaver", "transforming again folds it back")

	# transform attack: transform pressed during a combo swings straight into the other form
	await _reset(2.0, &"hunter_axe")
	player.request(&"attack")
	await _seconds(0.35)
	var after_first := golem.health
	player.request(&"transform")
	await _frames(2)
	_check(player.form == &"poleaxe" and player.state == Player.State.ATTACK, "transform mid-combo is a transform attack")
	await _seconds(0.9)
	_check(after_first - golem.health >= WeaponData.FORMS[&"poleaxe"].transform_attack.damage - 1.0,
		"the transform attack deals its damage (%.0f)" % (after_first - golem.health))

	# reach: the whip hits from where the cane can't
	await _reset(3.8, &"threaded_cane")
	player.request(&"attack")
	await _seconds(0.8)
	_check(golem.health == golem.max_health, "the cane can't reach from 3.8 m")
	await _reset(3.8, &"threaded_cane", 1)
	player.request(&"attack")
	await _seconds(1.0)
	_check(golem.health < golem.max_health, "the whip can (%.0f)" % (golem.max_health - golem.health))

	# heavy and charged heavy
	await _reset(2.0, &"holy_sword")
	player.request(&"heavy")
	await _seconds(1.2)
	var heavy := golem.max_health - golem.health
	_check(heavy >= 79.0, "the heavy attack hits hard (%.0f)" % heavy)
	await _reset(2.0, &"holy_sword")
	Input.action_press("heavy_attack")
	player.request(&"heavy")
	await _seconds(1.2)
	Input.action_release("heavy_attack")
	await _seconds(0.8)
	_check(golem.max_health - golem.health > heavy * 1.3, "holding it charges it (%.0f)" % (golem.max_health - golem.health))

	# --- rally
	await _reset(2.6, &"saw_cleaver")
	golem.start_attack(&"Sweep")
	await _seconds(1.6)
	var lost := player.max_health - player.health
	_check(lost > 0.0 and is_equal_approx(player.rally, lost), "a hit leaves its damage as rally (%.0f)" % player.rally)
	await _seconds(0.5)
	var hp := player.health
	var rally_before := player.rally
	player.request(&"attack")
	await _seconds(0.6)
	_check(player.health > hp and player.rally < rally_before,
		"hitting back wins health back (+%.1f)" % (player.health - hp))
	await _seconds(6.0)
	_check(player.rally == 0.0, "unclaimed rally drains away")
	var hp_after := player.health
	_check(hp_after < player.max_health, "only the rallied part came back (hp %.0f)" % hp_after)
	# a new hit replaces the old rally
	await _reset(2.6, &"saw_cleaver")
	golem.start_attack(&"Sweep")
	await _seconds(1.6)
	await _reset_golem_only()
	golem.start_attack(&"Sweep")
	await _seconds(1.6)
	_check(is_equal_approx(player.rally, golem.hitboxes[&"hand_r"].damage) or player.rally <= 34.0,
		"a second hit replaces the rally with its own damage (%.0f)" % player.rally)

	# --- flask
	await _reset(6.0)
	player.health = 40.0
	player.request(&"drink")
	await _seconds(1.2)
	_check(is_equal_approx(player.health, 40.0 + player.flask_heal) and player.flasks == player.max_flasks - 1,
		"the flask heals and uses a charge")
	player.flasks = 0
	player.request(&"drink")
	await _frames(2)
	_check(player.state != Player.State.DRINK, "no drinking with an empty flask")

	# --- stamina
	await _reset(2.0)
	await _roll_forward()
	_check(player.stamina <= player.max_stamina - player.roll_cost + 0.5, "a roll spends stamina")
	await _reset(6.0)
	player.stamina = 0.0
	player._regen_wait = 5.0
	player.request(&"roll")
	await _frames(2)
	_check(player.state == Player.State.MOVE, "can't roll with an empty stamina bar")

	# --- poise break and critical hit
	await _reset(2.0, &"holy_sword", 1)
	_check(not golem.crit_open(), "no critical hit on a standing golem")
	var hits := 0
	while golem.state != Golem.State.STAGGERED and hits < 12:
		player.stamina = player.max_stamina
		player.request(&"heavy")
		await _seconds(1.6)
		hits += 1
	_check(golem.state == Golem.State.STAGGERED, "greatsword heavies break its poise (%d hits)" % hits)
	await _seconds(0.7)
	var hp_before := golem.health
	player.request(&"attack")
	await _frames(2)
	_check(player.state == Player.State.CRITICAL, "attacking it in front starts a critical hit")
	await _seconds(1.4)
	_check(hp_before - golem.health >= player.critical_damage - 1.0, "the critical hit deals %d" % int(hp_before - golem.health))
	await _seconds(2.0)
	_check(golem.state != Golem.State.STAGGERED, "the golem gets back up")

	# --- death
	await _reset(2.8)
	player.health = 10.0
	golem.start_attack(&"Slam")
	await _seconds(2.2)
	_check(player.state == Player.State.DEAD and player.rally == 0.0, "enough damage kills the player")

	# --- sound, effects and animation polish
	var missing_sfx := []
	for key in Sfx.SOUNDS:
		if not Sfx.has_sound(key):
			missing_sfx.append(key)
	_check(missing_sfx.is_empty(), "all %d sound effects load %s" % [Sfx.SOUNDS.size(), "" if missing_sfx.is_empty() else str(missing_sfx)])

	await _reset(2.0, &"holy_sword")
	player.request(&"attack")
	var trail_max := 0
	for i in 40:
		await _frames(1)
		trail_max = maxi(trail_max, player.trail.sample_count())
	_check(trail_max >= 3, "the weapon leaves a trail while it can hit (%d samples)" % trail_max)

	await _reset(3.0, &"threaded_cane", 1)
	_check(player.whip_rope.visible, "the whip shows its cord")
	await _frames(10)
	player.request(&"attack")
	var curl := 0.0
	for i in 50:
		await _frames(1)
		curl = maxf(curl, player.whip_rope.tip_offset_from_straight())
	_check(curl > 0.3, "the cord trails and curls during a lash (%.2f m off straight)" % curl)
	await _reset(3.0, &"threaded_cane")
	_check(not player.whip_rope.visible, "the cord hides with the cane")

	await _reset(5.0)
	player.toggle_lock()
	Input.action_press("move_left")
	await _seconds(0.4)
	_check(player._anim_name == &"StrafeL", "moving sideways while locked on strafes (%s)" % player._anim_name)
	Input.action_release("move_left")
	Input.action_press("move_back")
	await _seconds(0.4)
	_check(player._anim_name == &"Run<", "backing away while locked on walks backwards (%s)" % player._anim_name)
	Input.action_release("move_back")
	player.toggle_lock()
	await _reset(5.0, &"saw_cleaver", 1)
	player.toggle_lock()
	Input.action_press("move_right")
	await _seconds(0.4)
	_check(player._anim_name == &"TwoH_StrafeR", "two-handed forms strafe two-handed (%s)" % player._anim_name)
	Input.action_release("move_right")
	player.toggle_lock()

	# --- settings and menus
	var old: float = Game.settings.mouse_sensitivity
	Game.set_setting("mouse_sensitivity", 1.7)
	var cfg := ConfigFile.new()
	cfg.load(Game.SETTINGS_PATH)
	_check(is_equal_approx(cfg.get_value("settings", "mouse_sensitivity", 0.0), 1.7), "settings save to disk")
	Game.set_setting("mouse_sensitivity", old)

	main.queue_free()
	await _frames(3)
	Game.skip_title = false
	var m2 = load("res://scenes/main.tscn").instantiate()
	add_child(m2)
	await _frames(5)
	var menus = m2.get_node("Menus")
	_check(menus.current() == &"title" and not m2.player.input_enabled and m2.camera_rig.cinematic,
		"a new game opens on the title screen with the camera circling")
	menus.start_pressed.emit()
	await _frames(2)
	_check(menus.current() == &"loadout", "Fight opens the loadout")
	menus._choose_weapon(2)
	await _seconds(0.3)
	_check(m2.phase == m2.Phase.FIGHT and m2.player.input_enabled and m2.player.weapon == &"threaded_cane",
		"picking a weapon starts the fight with it")
	m2.pause()
	_check(get_tree().paused and menus.current() == &"pause", "pause stops the game and opens the pause menu")
	menus.show_screen(&"settings")
	menus.back()
	_check(menus.current() == &"pause", "back from settings returns to the pause menu")
	m2.resume()
	_check(not get_tree().paused and not menus.is_open(), "resume closes it")

	print("RESULT: %d failure(s)" % failures)
	get_tree().quit(failures)


func _roll_forward() -> void:
	Input.action_press("move_forward")
	player.request(&"roll")
	await _frames(2)
	Input.action_release("move_forward")


func _reset_golem_only() -> void:
	golem.anim.play(&"Idle", 0.0)
	golem._enter(Golem.State.RECOVER)
	golem._recover_for = 999.0
	player._enter(Player.State.MOVE)
	await _frames(10)


func _reset(distance: float, weapon_id := &"saw_cleaver", form := 0) -> void:
	golem.start_attack(&"Slam")  # cancel whatever it was doing
	golem._enter(Golem.State.RECOVER)
	golem._recover_for = 999.0
	golem._in_critical = false
	for hb in golem.hitboxes.values():
		hb.active = false
	golem.anim.play(&"Idle", 0.0)
	golem.rotation.y = PI
	golem.health = golem.max_health
	golem.poise = golem.max_poise
	player.equip(weapon_id)
	if form == 1:
		player._set_form(1)
	player.health = player.max_health
	player.rally = 0.0
	player.stamina = player.max_stamina
	player.flasks = player.max_flasks
	player._buffered = &""
	player._last_hit_token = -1
	player._enter(Player.State.MOVE)
	player.velocity = Vector3.ZERO
	player.global_position = golem.global_position + golem._forward() * distance
	player.model.rotation.y = atan2(golem._forward().x, golem._forward().z)  # face the golem
	player.camera_rig.yaw.rotation.y = player.model.rotation.y
	player.reset_physics_interpolation()
	await _frames(20)


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _seconds(t: float) -> void:
	await _frames(int(round(t * 60.0)))
