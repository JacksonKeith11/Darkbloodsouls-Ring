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
	_check(golem.anim.has_animation(&"Slam") and golem.anim.has_animation(&"Sweep"), "golem has its attack animations")

	player.toggle_lock()
	_check(player.lock_target == golem, "lock-on picks the golem")
	player.toggle_lock()
	_check(player.lock_target == null, "pressing lock-on again releases it")

	# standing still in front of the slam
	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(2.2)
	_check(player.health < player.max_health, "the slam hits a player standing in front (hp %d)" % player.health)
	_check(player.state == Player.State.STAGGER or player.health < player.max_health, "being hit staggers or hurts")

	# a roll timed so the i-frames cover the active frames (fists 44-50, shockwave 46-50 at 30 fps)
	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(44.0 / 30.0 - 0.06)
	player.request(&"roll")  # no stick input: rolls the way it faces, into the golem, and stays put
	await _seconds(1.0)
	_check(player.health == player.max_health, "a well-timed roll avoids the slam (hp %d)" % player.health)

	# rolling far too early: the i-frames are over before the fists land
	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(0.7)
	player.request(&"roll")
	await _seconds(1.6)
	_check(player.health < player.max_health, "rolling too early still gets hit (hp %d)" % player.health)

	# the sweep reaches a player beside the golem's front
	await _reset(2.6)
	golem.start_attack(&"Sweep")
	await _seconds(1.8)
	_check(player.health < player.max_health, "the sweep hits (hp %d)" % player.health)

	# one attack only lands once even when fist and shockwave both overlap
	await _reset(2.8)
	golem.start_attack(&"Slam")
	await _seconds(2.4)
	_check(player.health >= player.max_health - 42.0, "fist + shockwave count as one hit (hp %d)" % player.health)

	# the sword damages the golem, and a roll costs stamina
	await _reset(2.0)
	player.request(&"attack")
	await _seconds(0.6)
	_check(golem.health < golem.max_health, "the sword hits the golem (golem hp %d)" % golem.health)
	var before := player.stamina
	await _seconds(0.5)
	before = player.stamina
	player.request(&"roll")
	await _frames(2)
	_check(player.stamina <= before - player.roll_cost + 0.5, "a roll spends stamina")

	# two-hit combo: the second press during recovery chains
	await _reset(2.0)
	player.request(&"attack")
	await _seconds(0.4)
	player.request(&"attack")
	await _seconds(0.1)
	_check(player.state == Player.State.ATTACK and player._combo_index == 1, "a second press chains the combo")

	# no stamina, no roll
	await _reset(6.0)
	player.stamina = 0.0
	player._regen_wait = 5.0
	player.request(&"roll")
	await _frames(2)
	_check(player.state != Player.State.ROLL, "can't roll with an empty stamina bar")

	# death
	await _reset(2.8)
	player.health = 10.0
	golem.start_attack(&"Slam")
	await _seconds(2.2)
	_check(player.state == Player.State.DEAD, "enough damage kills the player")

	print("RESULT: %d failure(s)" % failures)
	get_tree().quit(failures)


func _reset(distance: float) -> void:
	golem.start_attack(&"Slam")  # cancel whatever it was doing
	golem._enter(Golem.State.RECOVER)
	golem._recover_for = 999.0
	for hb in golem.hitboxes.values():
		hb.active = false
	golem.anim.play(&"Idle", 0.0)
	golem.rotation.y = PI
	golem.health = golem.max_health
	player.health = player.max_health
	player.stamina = player.max_stamina
	player._buffered = &""
	player._last_hit_token = -1
	player._enter(Player.State.MOVE)
	player.velocity = Vector3.ZERO
	player.global_position = golem.global_position + golem._forward() * distance
	player.model.rotation.y = atan2(golem._forward().x, golem._forward().z)  # face the golem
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
