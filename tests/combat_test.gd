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
	add_child(main)
	player = main.get_node("Player")
	golem = main.get_node("Golem")
	golem.ai_enabled = false
	await _frames(5)

	_check(golem.hurtboxes.size() == 9 and golem.hitboxes.size() == 5, "golem builds 9 hurtboxes and 5 hitboxes")
	_check(golem.anim.has_animation(&"Slam") and golem.anim.has_animation(&"Stagger"), "golem has its animations")
	var missing := []
	for a in ["Idle", "Run", "Roll", "Backstep", "Light1", "Light2", "Heavy", "Block", "Drink", "Hit", "Knockdown", "Death", "Critical"]:
		if not player.anim.has_animation(a):
			missing.append(a)
	_check(missing.is_empty(), "knight has all 13 animations %s" % ("" if missing.is_empty() else str(missing)))

	player.toggle_lock()
	_check(player.lock_target == golem, "lock-on picks the golem")
	player.toggle_lock()
	_check(player.lock_target == null, "pressing lock-on again releases it")

	# --- getting hit
	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(2.2)
	_check(player.health < player.max_health, "the slam hits a player standing in front (hp %d)" % player.health)

	# a roll timed so the i-frames cover the live frames (fists 44-50, shockwave 46-50 at 30 fps),
	# rolling forward into the golem so it doesn't simply roll out of reach
	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(44.0 / 30.0 - 0.06)
	Input.action_press("move_forward")
	player.request(&"roll")
	await _frames(2)
	Input.action_release("move_forward")
	_check(player.state == Player.State.ROLL, "roll with the stick held rolls")
	await _seconds(1.0)
	_check(player.health == player.max_health, "a well-timed roll avoids the slam (hp %d)" % player.health)

	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(0.7)
	Input.action_press("move_forward")
	player.request(&"roll")
	await _frames(2)
	Input.action_release("move_forward")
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

	# --- backstep
	await _reset(3.0)
	var start := player.global_position
	player.request(&"roll")
	await _frames(2)
	_check(player.state == Player.State.BACKSTEP, "roll with no stick input backsteps")
	await _seconds(0.5)
	var moved := player.global_position - start
	_check(moved.dot(golem._forward()) > 1.2, "the backstep moves away from where it faces (%.2f m)" % moved.dot(golem._forward()))

	# --- blocking
	await _reset(2.6)
	Input.action_press("block")
	await _seconds(0.3)
	_check(player.blocking, "holding block raises the shield")
	golem.start_attack(&"Sweep")
	await _seconds(1.8)
	var blocked_hp := player.health
	_check(blocked_hp > player.max_health - 10.0 and blocked_hp < player.max_health,
		"a blocked sweep only chips (hp %.1f)" % blocked_hp)
	_check(player.stamina < player.max_stamina - 30.0, "blocking costs stamina (%.0f)" % player.stamina)
	_check(player.state != Player.State.STAGGER, "a held block doesn't stagger")
	# guard break: almost no stamina left
	await _reset(2.6)
	await _seconds(0.3)
	player.stamina = 10.0
	player._regen_wait = 10.0
	golem.start_attack(&"Sweep")
	await _seconds(1.55)
	_check(player.state == Player.State.STAGGER and player.health < player.max_health - 10.0,
		"blocking with too little stamina breaks the guard (hp %.0f)" % player.health)
	Input.action_release("block")

	# --- flask
	await _reset(6.0)
	player.health = 40.0
	player.request(&"drink")
	await _frames(2)
	_check(player.state == Player.State.DRINK and player.flasks == player.max_flasks - 1, "drinking uses a flask charge")
	await _seconds(1.2)
	_check(is_equal_approx(player.health, 40.0 + player.flask_heal), "the flask heals (hp %.0f)" % player.health)
	player.flasks = 0
	player.request(&"drink")
	await _frames(2)
	_check(player.state != Player.State.DRINK, "no drinking with an empty flask")

	# --- attacks
	await _reset(2.0)
	player.request(&"attack")
	await _seconds(0.6)
	var light_dmg := golem.max_health - golem.health
	_check(light_dmg > 0.0, "the sword hits the golem (%.0f damage)" % light_dmg)
	await _reset(2.0)
	player.request(&"attack")
	await _seconds(0.4)
	player.request(&"attack")
	await _seconds(0.1)
	_check(player.state == Player.State.ATTACK and player._attack == &"light2", "a second press chains the combo")
	await _reset(2.0)
	player.request(&"heavy")
	await _seconds(1.0)
	var heavy_dmg := golem.max_health - golem.health
	_check(heavy_dmg > light_dmg * 1.5, "the heavy attack hits harder (%.0f)" % heavy_dmg)
	await _reset(2.0)
	Input.action_press("heavy_attack")
	player.request(&"heavy")
	await _seconds(1.2)
	Input.action_release("heavy_attack")
	await _seconds(0.6)
	var charged := golem.max_health - golem.health
	_check(charged > heavy_dmg * 1.3, "holding the heavy attack charges it (%.0f)" % charged)
	await _reset(2.0)
	before_roll_stamina_check()
	await _frames(2)
	_check(player.stamina <= player.max_stamina - player.roll_cost + 0.5, "a roll spends stamina")
	await _reset(6.0)
	player.stamina = 0.0
	player._regen_wait = 5.0
	player.request(&"roll")
	await _frames(2)
	_check(player.state == Player.State.MOVE, "can't roll with an empty stamina bar")

	# --- poise break and critical hit
	await _reset(2.0)
	_check(not golem.crit_open(), "no critical hit on a standing golem")
	var hits := 0
	while golem.state != Golem.State.STAGGERED and hits < 12:
		player.stamina = player.max_stamina
		player.request(&"heavy")
		await _seconds(1.3)
		hits += 1
	_check(golem.state == Golem.State.STAGGERED, "enough heavy hits break its poise (%d hits)" % hits)
	await _seconds(0.7)
	_check(golem.crit_open(), "a kneeling golem is open to a critical hit")
	var hp_before := golem.health
	player.request(&"attack")
	await _frames(2)
	_check(player.state == Player.State.CRITICAL, "attacking it in front starts a critical hit")
	await _seconds(1.4)
	_check(hp_before - golem.health >= player.critical_damage - 1.0,
		"the critical hit deals %d damage" % int(hp_before - golem.health))
	_check(not golem.crit_open(), "only one critical hit per stagger")
	await _seconds(2.0)
	_check(golem.state != Golem.State.STAGGERED, "the golem gets back up")

	# --- death
	await _reset(2.8)
	player.health = 10.0
	golem.start_attack(&"Slam")
	await _seconds(2.2)
	_check(player.state == Player.State.DEAD, "enough damage kills the player")

	print("RESULT: %d failure(s)" % failures)
	get_tree().quit(failures)


func before_roll_stamina_check() -> void:
	Input.action_press("move_forward")
	player.request(&"roll")
	await _frames(1)
	Input.action_release("move_forward")


func _reset(distance: float) -> void:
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
	player.health = player.max_health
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
