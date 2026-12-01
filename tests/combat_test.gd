extends Node
## Headless combat checks. Run from the project folder:
##   godot --headless --fixed-fps 60 res://tests/combat_test.tscn
## Add `-- hunter` or `-- executioner` to run only that boss's checks (about a minute).
## Exits with the number of failures (0 = all passed).

var main: Node3D
var player: Player
var golem: Golem
var failures := 0
## Where the golem starts. _reset() puts it back here: the free fight leaves it wherever its
## (random) AI took it, and a check placed relative to it could end up past the arena wall.
var golem_home: Vector3


func _ready() -> void:
	Game.boss_id = &"golem"
	if "hunter" in OS.get_cmdline_user_args():
		await _hunter_checks()
		print("RESULT: %d failure(s)" % failures)
		get_tree().quit(failures)
		return
	if "executioner" in OS.get_cmdline_user_args():
		await _executioner_checks()
		print("RESULT: %d failure(s)" % failures)
		get_tree().quit(failures)
		return
	if "clockwork" in OS.get_cmdline_user_args():
		await _clockwork_checks()
		print("RESULT: %d failure(s)" % failures)
		get_tree().quit(failures)
		return
	if "updater" in OS.get_cmdline_user_args():
		await _updater_checks()
		print("RESULT: %d failure(s)" % failures)
		get_tree().quit(failures)
		return
	if "modes" in OS.get_cmdline_user_args():
		await _mode_checks()
		print("RESULT: %d failure(s)" % failures)
		get_tree().quit(failures)
		return
	main = load("res://scenes/main.tscn").instantiate()
	main.start_menus = false
	add_child(main)
	player = main.get_node("Player")
	golem = main.get_node("Golem")
	golem.ai_enabled = false
	golem_home = golem.global_position
	await _frames(5)

	_check(golem.hurtboxes.size() == 9 and golem.hitboxes.size() == 11, "golem builds 9 hurtboxes and 11 hitboxes")
	var missing := []
	for a in ["Idle", "Run", "Roll", "Backstep", "Light1", "Light2", "Heavy", "Drink", "Hit", "Knockdown", "Death",
			"Critical", "Thrust", "Lash", "Spin", "Transform", "TwoH_Idle", "TwoH_Run", "TwoH_Slash", "TwoH_Sweep", "TwoH_Heavy",
			"Light3", "Heavy2", "RollSlash", "Leap", "TwoH_Overhead", "TwoH_Heavy2", "TwoH_Rising", "TwoH_Leap", "TwoH_Thrust",
			"Twin_Cross", "Twin_Rend", "StrafeFL", "StrafeFR", "StrafeBL", "StrafeBR",
			"TwoH_StrafeFL", "TwoH_StrafeFR", "TwoH_StrafeBL", "TwoH_StrafeBR"]:
		if not player.anim.has_animation(a):
			missing.append(a)
	_check(missing.is_empty(), "knight has all 40 animations %s" % ("" if missing.is_empty() else str(missing)))
	_check(player._meshes.size() == 14 and player._offhand_meshes.size() == 1,
		"all 14 weapon forms and the off-hand blade are loaded (%d, %d)" % [player._meshes.size(), player._offhand_meshes.size()])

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
	var tell_glow := 0.0
	while golem.anim.current_animation_position * 30.0 < 29.0:
		await _frames(1)
	tell_glow = golem.glow_level()
	await _seconds(0.4)
	var after_glow := golem.glow_level()
	await _seconds(0.5)
	_check(player.health < player.max_health, "the sweep hits (hp %d)" % player.health)
	_check(tell_glow > 2.0 and after_glow < 1.2, "its core flares while the sweep can be parried, and only then (%.1f, then %.1f)" % [tell_glow, after_glow])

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

	# --- Bloodborne's dodge: locked on, it's a quickstep
	await _reset(4.0)
	_lock(true)
	var qs_start := player.global_position
	Input.action_press("move_left")
	player.request(&"roll")
	await _frames(2)
	Input.action_release("move_left")
	_check(player.state == Player.State.QUICKSTEP and player._anim_name == &"QuickstepL",
		"locked on, dodging sideways quicksteps (%s)" % player._anim_name)
	await _seconds(0.4)
	var qs_moved := (player.global_position - qs_start).length()
	_check(qs_moved > 2.2 and qs_moved < 3.2, "the quickstep covers about 2.7 m (%.2f m)" % qs_moved)
	_check(player.state == Player.State.MOVE, "and is over in about a third of a second")
	await _reset(4.0)
	_lock(true)
	player.request(&"roll")
	await _frames(2)
	_check(player.state == Player.State.QUICKSTEP and player._anim_name == &"QuickstepB", "locked on with no direction, it quicksteps back")
	await _reset(4.0)
	_lock(true)
	await _roll_forward()
	_check(player.state == Player.State.ROLL, "locked on, dodging straight at the target still rolls")
	await _reset(4.0, &"saw_cleaver", 1)
	_lock(true)
	Input.action_press("move_right")
	player.request(&"roll")
	await _frames(2)
	Input.action_release("move_right")
	_check(player._anim_name == &"TwoH_QuickstepR", "two-handed forms quickstep two-handed (%s)" % player._anim_name)
	await _reset(2.8)
	_lock(true)
	golem.start_attack(&"Slam")
	await _seconds(44.0 / 30.0 - 0.04)
	Input.action_press("move_left")
	player.request(&"roll")
	await _frames(2)
	Input.action_release("move_left")
	await _seconds(1.0)
	_check(player.health == player.max_health, "a timed quickstep dodges the slam (hp %d)" % player.health)
	_lock(false)
	await _reset(4.0)
	golem._rolls.clear()
	_lock(true)
	player.request(&"roll")
	await _seconds(0.5)
	_check(golem.recent_rolls() == 1, "the golem counts quicksteps as dodges")
	_lock(false)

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
	player.request(&"transform")  # pressed during the live frames: held until the combo point
	await _frames(2)
	var still_first: bool = player.form == &"axe"
	await _seconds(0.25)
	_check(still_first and player.form == &"poleaxe" and player.state == Player.State.ATTACK,
		"transform mid-combo is a transform attack, once the swing lets it out")
	await _seconds(0.9)
	_check(after_first - golem.health >= WeaponData.FORMS[&"poleaxe"].transform_attack.damage - 1.0,
		"the transform attack deals its damage (%.0f)" % (after_first - golem.health))

	# melee feel: combos keep a rhythm, the lunge plants then steps, and hits land with hit-stop
	await _reset(6.0, &"saw_cleaver")
	var first_swing: Dictionary = player.form_data().light[0]
	var chain_at: float = first_swing.windup + first_swing.active + first_swing.recovery * player.combo_from
	player.request(&"attack")
	await _frames(3)
	player.request(&"attack")  # mashed during the windup: held, not lost
	await _seconds(chain_at - 0.1)
	var held: bool = player._combo == 1 and player._buffered == &"attack"
	await _seconds(0.15)
	_check(held and player._combo == 2 and player.state == Player.State.ATTACK,
		"a press during the windup chains the next swing at the combo point (%.2f s), not before" % chain_at)
	await _reset(6.0, &"holy_sword")
	var lunge_move: Dictionary = player.form_data().light[0]
	var lunge_from := player.global_position
	player.request(&"attack")
	await _seconds(lunge_move.windup * 0.4)
	var early := player.global_position.distance_to(lunge_from)
	await _seconds(lunge_move.windup * 0.6 + lunge_move.active)
	var whole := player.global_position.distance_to(lunge_from)
	_check(early < whole * 0.2 and whole > lunge_move.lunge * (lunge_move.windup + lunge_move.active) * 0.4,
		"the lunge plants first, then steps (%.2f of %.2f m by 40%% of the windup)" % [early, whole])
	await _reset(2.0, &"saw_cleaver")
	var stop_scale := [1.0]
	var on_land := func(_h: Hurtbox) -> void: stop_scale[0] = Engine.time_scale
	player.sword_hitbox.landed.connect(on_land)
	player.request(&"attack")
	await _seconds(0.8)
	player.sword_hitbox.landed.disconnect(on_land)
	await _seconds(0.3)
	_check(stop_scale[0] < 0.5 and Engine.time_scale == 1.0, "a landed swing has a beat of hit-stop (time scale %.2f)" % stop_scale[0])

	# --- movesets: chains with finishers, heavy follow-ups, dodge and sprint attacks, hyper armour
	await _reset(6.0, &"saw_cleaver")
	var seen := await _swings(&"attack", 4)
	_check(seen == [&"Light2", &"Light1", &"Light2", &"Light3"], "mashing light runs the cleaver's chain to its overhead finisher %s" % str(seen))
	await _reset(6.0, &"saw_cleaver")
	seen = await _swings(&"heavy", 2)
	_check(seen == [&"Heavy", &"Heavy2"], "a second heavy press follows up with the other heavy %s" % str(seen))
	await _reset(6.0, &"saw_cleaver")
	player.request(&"heavy")
	await _seconds(0.3)
	seen = await _swings(&"attack", 1)
	_check(seen == [&"Light1"], "a light after a heavy carries on into the chain's second swing %s" % str(seen))
	await _reset(6.0, &"saw_cleaver")
	Input.action_press("move_forward")
	player.request(&"roll")
	await _frames(2)
	Input.action_release("move_forward")
	await _seconds(0.2)
	player.request(&"attack")
	await _seconds(0.4)
	_check(player.state == Player.State.ATTACK and player._anim_name == &"RollSlash", "attacking out of a roll is the rolling slash (%s)" % player._anim_name)
	await _reset(6.0, &"holy_sword")
	player.request(&"roll")  # no stick, not locked on: the backstep
	await _frames(2)
	var stepped_back: bool = player.state == Player.State.BACKSTEP
	player.request(&"attack")
	await _seconds(0.4)
	_check(stepped_back and is_same(player._move, player.form_data().backstep_attack), "attacking out of a backstep is the lunging thrust")
	await _reset(8.0, &"hunter_axe")
	player.model.rotation.y += PI  # face away from the golem, toward open ground
	player.camera_rig.yaw.rotation.y = player.model.rotation.y
	Input.action_press("roll")
	Input.action_press("move_forward")
	await _seconds(1.0)
	var sprinting: bool = player._sprinting and player._horizontal_speed() > player.sprint_attack_speed
	player.request(&"attack")
	await _frames(3)
	Input.action_release("move_forward")
	Input.action_release("roll")
	_check(sprinting and player.state == Player.State.ATTACK and player._anim_name == &"Leap", "attacking while sprinting is the leap (%s)" % player._anim_name)
	await _seconds(1.2)
	# hyper armour: the greatsword's swing carries on through a flinch, but not a knockdown
	await _reset(6.0, &"holy_sword", 1)
	var blow := Hitbox.new()
	blow.damage = 5.0
	blow.stagger = 1
	add_child(blow)
	blow.global_position = player.global_position + Vector3(0, 1, 1)
	player.request(&"attack")
	await _seconds(0.15)
	blow.token = 2001
	player.take_hit(blow, player.hurtbox)
	var kept_swinging: bool = player.state == Player.State.ATTACK and player.health < player.max_health
	blow.stagger = 2
	blow.token = 2002
	player.take_hit(blow, player.hurtbox)
	_check(kept_swinging and player.state == Player.State.STAGGER, "a greatsword swing shrugs off a flinch but not a knockdown")
	await _reset(6.0, &"saw_cleaver")
	player.request(&"attack")
	await _seconds(0.1)
	blow.stagger = 1
	blow.token = 2003
	player.take_hit(blow, player.hurtbox)
	_check(player.state == Player.State.STAGGER, "a cleaver's light swing has no armour: a flinch interrupts it")
	blow.queue_free()
	# dual wielding: the Twin Fangs split into a blade in each hand, and the gun goes away
	await _reset(6.0, &"twin_fangs", 1)
	var refusal := [&""]
	var on_refuse := func(r: StringName) -> void: refusal[0] = r
	player.refused.connect(on_refuse)
	player.request(&"shoot")
	player.refused.disconnect(on_refuse)
	var off: Node3D = player._offhand_meshes["fangs_offhand"]
	seen = await _swings(&"attack", 1)
	_check(off.visible and not player.pistol.visible and refusal[0] == &"gun_holstered" and seen == [&"Twin_Cross"]
			and player._anim_prefix() == "",
		"the split Twin Fangs hold a blade in each hand, put the gun away and cross-cut %s" % str(seen))
	await _reset(6.0, &"twin_fangs", 0)
	_check(not player._offhand_meshes["fangs_offhand"].visible and player.pistol.visible, "joined again, the off-hand blade goes and the gun comes back")
	# online: every move of every form has a key that finds it again on another machine
	var unkeyed := []
	for w in WeaponData.ORDER:
		for f in 2:
			player.equip(w)
			player._set_form(f)
			var fd := player.form_data()
			var moves: Array = fd.light + fd.heavy + [fd.transform_attack, fd.roll_attack, fd.backstep_attack, fd.sprint_attack]
			for mv in moves:
				if not is_same(player._move_from_key(player._move_key(mv)), mv):
					unkeyed.append("%s %s" % [player.form, mv.anim])
				if not WeaponData.ANIM_MARKS.has(mv.anim):
					unkeyed.append("%s %s (no marks)" % [player.form, mv.anim])
	_check(unkeyed.is_empty(), "every move of every form replicates by key and has animation marks %s" % str(unkeyed))
	# every swing of every moveset connects from 2 m (the new arcs reach what the old ones did)
	var whiffs := []
	for w in WeaponData.ORDER:
		for f in 2:
			await _reset(2.0, w, f)
			var fd := player.form_data()
			var moves: Array = fd.light + fd.heavy + [fd.transform_attack, fd.roll_attack, fd.backstep_attack, fd.sprint_attack]
			for mv in moves:
				await _reset_golem_only()
				golem.health = golem.max_health
				player.global_position = golem.global_position + golem._forward() * 2.0
				player.model.rotation.y = atan2(golem._forward().x, golem._forward().z)
				player.velocity = Vector3.ZERO
				player.stamina = player.max_stamina
				player.reset_physics_interpolation()
				await _frames(2)
				player._start_attack(mv)
				await _seconds(float(mv.windup) + float(mv.active) + 0.1)
				if golem.health >= golem.max_health:
					whiffs.append("%s %s" % [player.form, mv.anim])
				await _seconds(float(mv.recovery))
	_check(whiffs.is_empty(), "every swing of every moveset lands from 2 m %s" % str(whiffs))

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
	# hit back from the usual 2 m at an idle golem (the sweep leaves both at the edge of the cleaver's
	# reach, where a hit depends on where the golem's arm is in its follow-through)
	await _reset_golem_only()
	player.global_position = golem.global_position + golem._forward() * 2.0
	player.model.rotation.y = atan2(golem._forward().x, golem._forward().z)
	player.reset_physics_interpolation()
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

	# --- boss hit reactions: a heavy blow between its attacks makes it flinch away from the blow,
	# never twice in a row; a light one only shoves it; mid-attack a heavy one jolts it but the attack goes on
	await _reset(3.0)
	var jab := Hitbox.new()
	jab.source = player
	jab.stagger = 1
	add_child(jab)
	player.global_position = golem.global_position + golem.global_basis.x * 3.0  # at its right
	jab.global_position = player.global_position + Vector3.UP
	jab.damage = 20.0
	jab.poise_damage = 5.0
	jab.token = 4001
	golem.take_hit(jab, golem.hurtboxes[0])
	var shoved: bool = golem.model.position.length() > 0.03 and golem.state == Golem.State.RECOVER
	jab.damage = 90.0
	jab.poise_damage = 40.0
	jab.token = 4002
	golem.take_hit(jab, golem.hurtboxes[0])
	var flinched: bool = golem.state == Golem.State.FLINCH and golem.anim.current_animation == &"FlinchR"
	await _seconds(1.2)
	var recovered: bool = golem.state != Golem.State.FLINCH
	golem._enter(Golem.State.RECOVER)
	jab.token = 4003
	golem.take_hit(jab, golem.hurtboxes[0])
	_check(shoved and flinched and recovered and golem.state == Golem.State.RECOVER,
		"a light blow shoves the golem; a heavy one from its right makes it flinch that way, then not again for a while")
	await _reset(4.0)
	golem.start_attack(&"Sweep")
	await _frames(12)
	jab.global_position = player.global_position + Vector3.UP
	jab.token = 4004
	golem.take_hit(jab, golem.hurtboxes[0])
	var jolt_at: float = golem.anim.current_animation_position
	await _frames(2)
	_check(golem.state == Golem.State.ATTACK and is_equal_approx(golem.anim.current_animation_position, jolt_at),
		"mid-attack, a heavy blow jolts it (its swing holds for a beat) but doesn't interrupt it")
	await _seconds(0.3)
	jab.queue_free()

	# --- death
	await _reset(2.8)
	player.health = 10.0
	golem.start_attack(&"Slam")
	await _seconds(2.2)
	_check(player.state == Player.State.DEAD and player.rally == 0.0, "enough damage kills the player")

	# --- the golem's other moves
	_check(golem._glow_mats.size() > 0, "the golem's core glow material is found")
	await _reset(2.2, &"saw_cleaver", 0, true)
	golem.start_attack(&"Stomp")
	await _seconds(1.2)
	_check(player.health < player.max_health, "the stomp hits a player behind it (hp %d)" % player.health)

	await _reset(2.6)
	golem.start_attack(&"SweepBack")
	await _seconds(1.8)
	_check(player.health < player.max_health, "the backhand hits (hp %d)" % player.health)

	await _reset(9.0)
	var golem_start := golem.global_position
	golem.start_attack(&"Charge")
	await _seconds(2.0)
	_check(player.health < player.max_health and golem.global_position.distance_to(golem_start) > 4.0,
		"the charge closes 9 m and hits (moved %.1f m, hp %d)" % [golem.global_position.distance_to(golem_start), player.health])

	await _reset(2.8)
	golem.start_attack(&"DelayedSlam")
	await _seconds(44.0 / 30.0 - 0.06)
	await _roll_forward()
	await _seconds(2.4)
	_check(player.health < player.max_health, "a roll timed for the normal slam is caught by the delayed one (hp %d)" % player.health)

	await _reset(3.5, &"saw_cleaver", 0, true)
	golem.start_attack(&"Burst")
	var peak := 0.0
	for i in 140:
		await _frames(1)
		peak = maxf(peak, golem.glow_level())
	_check(player.health < player.max_health, "the core burst hits all round it (hp %d)" % player.health)
	_check(peak > 4.0, "the core swells before the burst (glow x%.1f)" % peak)

	# --- the golem's choices
	await _reset(6.0)
	var picks := {}
	for i in 200:
		var k := golem.choose_attack(10.0, 0.0)
		picks[k] = picks.get(k, 0) + 1
	_check(picks.has(&"Charge") and picks.has(&"") and not picks.has(&"Slam"), "from 10 m it charges or keeps walking %s" % str(picks))
	golem._behind_time = 1.0
	var stomp_only := true
	for i in 50:
		if golem.choose_attack(2.0, deg_to_rad(150.0)) != &"Stomp":
			stomp_only = false
	_check(stomp_only, "a player loitering behind it gets stomped")
	golem._behind_time = 0.0
	var base_delayed := 0
	for i in 600:
		golem._cooldowns.clear()
		if golem.choose_attack(3.0, 0.0) == &"DelayedSlam":
			base_delayed += 1
	golem._rolls = [golem._clock, golem._clock, golem._clock]
	var roll_delayed := 0
	for i in 600:
		golem._cooldowns.clear()
		if golem.choose_attack(3.0, 0.0) == &"DelayedSlam":
			roll_delayed += 1
	golem._rolls.clear()
	_check(roll_delayed > base_delayed * 2, "rolling a lot makes the delayed slam likelier (%d vs %d)" % [roll_delayed, base_delayed])
	var burst_in_one := false
	for i in 300:
		golem._cooldowns.clear()
		if golem.choose_attack(2.0, 0.0) == &"Burst":
			burst_in_one = true
	_check(not burst_in_one, "no core burst in phase one")

	await _reset(2.6)
	golem.ai_enabled = true
	golem.force_chain = 1.0
	golem.start_attack(&"Sweep")
	await _seconds(2.5)
	_check(golem._current == &"SweepBack" and golem.state == Golem.State.ATTACK, "the sweep can chain into the backhand (%s)" % golem._current)

	await _reset(1.6)
	var before_space := golem.global_position
	golem.ai_enabled = true
	golem._recover_for = 0.9
	await _seconds(0.8)
	var stepped := (golem.global_position - before_space).dot(-golem._forward())
	_check(stepped > 0.2, "crowded, it steps back (%.2f m)" % stepped)

	# --- phase two
	await _reset(2.0, &"holy_sword")
	golem.health = golem.max_health * 0.5 + 10.0
	player.request(&"attack")
	await _seconds(0.6)
	_check(golem.phase == 2 and golem._current == &"Roar", "at half health it roars into phase two")
	_check(golem.glow_level() > 1.5, "its core burns hotter (x%.1f)" % golem.glow_level())
	await _seconds(1.4)
	_check(player.global_position.distance_to(golem.global_position) > 3.0, "the roar shoves the player away (%.1f m)" % player.global_position.distance_to(golem.global_position))
	var burst_in_two := false
	for i in 300:
		golem._cooldowns.clear()
		if golem.choose_attack(2.0, 0.0) == &"Burst":
			burst_in_two = true
	_check(burst_in_two, "phase two adds the core burst")
	await _seconds(1.5)
	golem.start_attack(&"Sweep")
	await _frames(2)
	_check(is_equal_approx(golem.anim.speed_scale, golem.phase_two_speed), "phase two swings faster (x%.2f)" % golem.anim.speed_scale)

	# --- a free fight: the golem's AI against a target that moves around (60 s, both phases)
	await _reset(5.0)
	golem.ai_enabled = true
	golem._enter(Golem.State.CHASE)
	player.max_health = 100000.0
	player.health = 100000.0
	var used := {}
	var count := 0
	var token := golem._attack_token
	# the golem's own choices seeded too (randf), not just the target's wandering: one fight that's the
	# same every run (unseeded, about one run in six fell a single attack short of the count)
	seed(20261201)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for second in 60:
		if second == 30:
			golem.health = golem.max_health * 0.45
			golem._check_phase()
		if second % 2 == 0:
			var a := rng.randf_range(0.0, TAU)
			var r := rng.randf_range(1.8, 10.0)
			player._enter(Player.State.MOVE)
			player.global_position = golem.global_position + Vector3(cos(a), 0, sin(a)) * r
			player.reset_physics_interpolation()
		for f in 60:
			await _frames(1)
			if golem._attack_token != token:
				token = golem._attack_token
				used[golem._current] = used.get(golem._current, 0) + 1
				count += 1
	golem.ai_enabled = false
	player.max_health = 100.0
	_check(count >= 15 and used.size() >= 6, "in a free fight it keeps attacking and mixes it up (%d attacks: %s)" % [count, str(used)])
	_check(used.has(&"Roar") and used.has(&"Burst"), "the free fight reaches phase two and uses the burst")

	# --- the gun and parries
	await _reset(8.0, &"holy_sword")
	_lock(true)
	player.request(&"shoot")
	await _seconds(0.5)
	_check(player.bullets == player.max_bullets - 1 and golem.health < golem.max_health,
		"a shot uses a bullet and hits from 8 m (%.0f damage)" % (golem.max_health - golem.health))
	await _reset(5.0, &"holy_sword", 1)
	_lock(true)
	player.request(&"shoot")
	await _frames(3)
	_check(player.state != Player.State.SHOOT and player.bullets == player.max_bullets, "two-handed forms can't shoot")
	await _reset(5.0, &"holy_sword")
	player.bullets = 0
	player.request(&"shoot")
	await _frames(3)
	_check(player.state != Player.State.SHOOT, "no bullets, no shot")
	_lock(false)

	await _reset(3.5, &"holy_sword")
	_lock(true)
	golem.start_attack(&"Sweep")
	while golem.anim.current_animation_position * 30.0 < 27.0 - player.shoot_fire_at * 30.0:
		await _frames(1)
	player.request(&"shoot")
	await _seconds(0.3)
	_check(golem.state == Golem.State.STAGGERED and player.health == player.max_health,
		"a shot just before the sweep lands parries it (%s)" % Golem.State.keys()[golem.state])
	await _seconds(0.6)
	player.request(&"attack")
	await _frames(2)
	_check(player.state == Player.State.CRITICAL, "a parried golem takes a critical hit")
	await _seconds(1.5)
	await _reset(3.5, &"holy_sword")
	_lock(true)
	golem.start_attack(&"Sweep")
	await _seconds(0.2)
	player.request(&"shoot")
	await _seconds(0.3)
	_check(golem.state == Golem.State.ATTACK, "shooting too early doesn't parry")
	await _reset(4.0, &"holy_sword")
	_lock(true)
	golem.start_attack(&"Slam")
	await _seconds(1.2)
	player.request(&"shoot")
	await _seconds(0.3)
	_check(golem.state == Golem.State.ATTACK, "the slam can't be parried")
	_lock(false)

	# --- weapon skills and blood
	await _reset(2.0, &"saw_cleaver")
	player.request(&"skill")
	await _frames(2)
	_check(player.state != Player.State.ATTACK or player._move.get("skill", false) == false, "no skill without enough blood")
	player.request(&"attack")
	await _seconds(0.8)
	_check(player.blood > 0.0, "landing hits fills the blood bar (%.1f)" % player.blood)
	var skill_hp := {}
	for w in WeaponData.ORDER:
		for f in 2:
			await _reset(2.2, w, f)
			player.blood = player.max_blood
			var sk: Dictionary = player.skill_data()
			player.request(&"skill")
			await _frames(2)
			_check(is_equal_approx(player.blood, player.max_blood - sk.blood), "%s costs %d blood" % [sk.name, int(sk.blood)])
			await _seconds(sk.windup + sk.active + sk.recovery + 0.4)
			skill_hp[player.form] = golem.max_health - golem.health
	_check(skill_hp[&"cleaver"] >= 22.0 * 3 - 1.0, "Serrated Flurry hits three times (%.0f)" % skill_hp[&"cleaver"])
	_check(skill_hp[&"cleaver_ext"] >= 20.0 * 4, "Saw Grind keeps grinding (%.0f)" % skill_hp[&"cleaver_ext"])
	_check(skill_hp[&"cane"] >= 18.0 * 3, "Needle Flurry hits several times (%.0f)" % skill_hp[&"cane"])
	_check(skill_hp[&"poleaxe"] >= 45.0 * 2, "Whirlwind hits more than once (%.0f)" % skill_hp[&"poleaxe"])
	_check(skill_hp[&"axe"] == 0.0 and player._buff.is_empty(), "Hunter's Rally deals no damage itself")
	await _reset(10.0, &"holy_sword", 1)
	player.blood = player.max_blood
	player.request(&"skill")
	await _seconds(1.6)
	_check(golem.max_health - golem.health >= 89.0, "Moonlight Wave hits from 10 m (%.0f)" % (golem.max_health - golem.health))
	await _reset(1.9, &"hunter_axe")
	player.blood = player.max_blood
	player.request(&"skill")
	await _seconds(0.8)
	_check(player._buff_left > 10.0, "Hunter's Rally buffs you (%.0f s)" % player._buff_left)
	player.request(&"attack")
	await _seconds(0.7)
	_check(golem.max_health - golem.health >= 42.0 * 1.3 - 1.0, "buffed attacks hit harder (%.0f)" % (golem.max_health - golem.health))
	await _reset(3.8, &"threaded_cane", 1)
	player.blood = player.max_blood
	player._set_form(1)
	var crack_reach := player._hitbox_shape.size.y
	player.request(&"skill")
	await _seconds(0.4)
	_check(player._hitbox_shape.size.y > crack_reach * 1.3, "Whip Crack stretches the whip's reach")

	# --- soft-lock and switching targets
	await _reset(3.0)
	player.model.rotation.y += deg_to_rad(40.0)
	var off_before := rad_to_deg(player._facing().angle_to((golem.global_position - player.global_position).normalized()))
	player.request(&"attack")
	await _frames(3)
	var off_after := rad_to_deg(player._facing().angle_to(Vector3(golem.global_position.x - player.global_position.x, 0, golem.global_position.z - player.global_position.z).normalized()))
	_check(off_before > 30.0 and off_after < 8.0, "not locked on, an attack turns toward a nearby enemy (%.0f° → %.0f°)" % [off_before, off_after])
	await _seconds(1.0)
	var second: Golem = load("res://scenes/golem.tscn").instantiate()
	second.ai_enabled = false
	main.add_child(second)
	second.global_position = golem.global_position + Vector3(7.0, 0, 3.0)
	await _reset(6.0)
	await _frames(5)
	_lock(true)
	var first := player.lock_target
	player.switch_target(1)
	var after_right := player.lock_target
	player.switch_target(-1)
	_check(first == golem and after_right == second and player.lock_target == golem,
		"switching targets moves the lock and back")
	_lock(false)
	second.queue_free()
	await _frames(2)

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

	# --- secondary motion: the cape and the heads
	await _reset(6.0)
	var cape_idx: int = player.skeleton.find_bone("cape.1")
	var cape_rest: Quaternion = player.skeleton.get_bone_rest(cape_idx).basis.get_rotation_quaternion()
	var cape_swing := [0.0]
	# a skeleton modifier's result can only be read while it's applied
	var on_cape := func() -> void:
		var q: Quaternion = player.skeleton.get_bone_pose_rotation(cape_idx)
		cape_swing[0] = maxf(cape_swing[0], rad_to_deg(q.angle_to(cape_rest)))
	player.cape.modification_processed.connect(on_cape)
	Input.action_press("move_back")
	await _seconds(0.7)
	Input.action_release("move_back")
	player.cape.modification_processed.disconnect(on_cape)
	_check(cape_swing[0] > 8.0, "the cape swings as the knight runs (%.0f°)" % cape_swing[0])
	await _reset(5.0)
	_lock(true)
	await _seconds(0.5)
	_check(player.head_look.influence > 0.9 and golem.head_look.influence > 0.9,
		"locked on, the knight's head turns to the golem, and the golem's follows the knight")
	_lock(false)
	await _seconds(0.5)
	_check(player.head_look.influence < 0.1, "the knight's head turns back when the lock drops")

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
	await _reset(5.0)
	player.toggle_lock()
	Input.action_press("move_left")
	Input.action_press("move_back")
	await _seconds(0.4)
	var diag := player._anim_name
	Input.action_release("move_left")
	Input.action_release("move_back")
	var dirs := [Player._strafe_direction(1, 0), Player._strafe_direction(1, 1), Player._strafe_direction(0, 1),
		Player._strafe_direction(-1, 1), Player._strafe_direction(-1, 0), Player._strafe_direction(-1, -1),
		Player._strafe_direction(0, -1), Player._strafe_direction(1, -1)]
	_check(diag == &"StrafeBL" and dirs == ["Run", "StrafeFR", "StrafeR", "StrafeBR", "Back", "StrafeBL", "StrafeL", "StrafeFL"],
		"locked on, moving at a diagonal plays the diagonal strafe: eight directions (%s)" % diag)
	player.toggle_lock()
	# a repeated swing (the whip's lash, lash) crossfades through the clip's twin instead of snapping
	await _reset(6.0, &"threaded_cane", 1)
	var clips := []
	var lash_token := -1
	for i in 60 * 3:
		if i % 6 == 0:
			player.request(&"attack")
		await _frames(1)
		if player.state == Player.State.ATTACK and player.sword_hitbox.token != lash_token:
			lash_token = player.sword_hitbox.token
			clips.append(String(player.anim.current_animation))
			if clips.size() >= 2:
				break
	_check(clips == ["Lash", "Lash_b"], "a lash after a lash plays the clip's twin, so they blend %s" % str(clips))

	# --- the weapon hitbox follows the form (its size, and the step its in-between checks use)
	var fit_bad := []
	for w in WeaponData.ORDER:
		for f in 2:
			player.equip(w)
			if f == 1:
				player._set_form(1)
			var width: float = player.form_data().hitbox[2]
			if not is_equal_approx(player.sword_hitbox._extent, width) \
					or not player.sword_hitbox._debug[0].mesh.size.is_equal_approx(player._hitbox_shape.size):
				fit_bad.append(player.form)
	_check(fit_bad.is_empty(), "the weapon hitbox's sweep step and debug box match each form %s" % ("" if fit_bad.is_empty() else str(fit_bad)))

	# --- presses that can't happen say why
	await _reset(4.0, &"holy_sword", 1)
	var reasons: Array[StringName] = []
	var on_refused := func(r: StringName) -> void: reasons.append(r)
	player.refused.connect(on_refused)
	player.request(&"skill")
	player.request(&"shoot")
	player.flasks = 0
	player.request(&"drink")
	player.refused.disconnect(on_refused)
	_check(reasons == [&"blood", &"gun_holstered", &"flasks"], "refused presses report what's missing %s" % str(reasons))
	await _frames(2)
	_check(player.state == Player.State.MOVE, "a refused press doesn't start anything")

	# --- settings and menus
	var old: float = Game.settings.mouse_sensitivity
	Game.set_setting("mouse_sensitivity", 1.7)
	var cfg := ConfigFile.new()
	cfg.load(Game.SETTINGS_PATH)
	_check(is_equal_approx(cfg.get_value("settings", "mouse_sensitivity", 0.0), 1.7), "settings save to disk")
	Game.set_setting("mouse_sensitivity", old)

	# --- a party of two: the boss scales, picks its target, and the fight goes on when one falls
	await _reset(10.0)
	var base_health := golem.max_health
	var ally: Player = load("res://scenes/player.tscn").instantiate()
	ally.name = "Ally"
	ally.input_enabled = false
	main.add_child(ally)
	main.players.append(ally)
	main._bind_party()
	_check(is_equal_approx(golem.max_health, base_health * 1.75) and is_equal_approx(golem.health, golem.max_health),
		"with two knights the boss has 75%% more health (%.0f)" % golem.max_health)
	ally.global_position = golem.global_position + golem._forward() * 3.0 + Vector3(1.5, 0, 0)
	ally.reset_physics_interpolation()
	golem.set_target(player)
	golem._retarget_left = 0.0
	golem.ai_enabled = true
	await _frames(3)
	golem.ai_enabled = false
	_check(golem.target == ally, "it goes after the nearer knight")
	main.phase = main.Phase.FIGHT  # an earlier check ended the fight
	player._die()
	await _frames(2)
	_check(main.phase != main.Phase.OVER and main.camera_rig.player == ally,
		"one knight down: the fight goes on, and the camera follows the one still standing")
	main.camera_rig.player = player
	main.players.erase(ally)
	ally.queue_free()
	main._bind_party()
	golem.set_target(player)
	await _reset(3.0)
	_check(is_equal_approx(golem.max_health, base_health), "alone again, its health is back to normal")

	# --- the HUD's feedback: a run of hits counted by the boss's name, a red edge when you're low
	await _reset(1.8)
	var hud_fb = main.get_node("HUD")
	player.request(&"attack")
	await _seconds(0.7)
	player.request(&"attack")
	await _seconds(0.7)
	var counted: String = hud_fb.boss_damage.text
	_check(counted.to_int() == roundi(golem.max_health - golem.health) and counted.to_int() > 0,
		"the boss bar counts a run of hits (%s)" % counted)
	await _seconds(2.0)
	_check(hud_fb.boss_damage.modulate.a < 0.1, "and the count fades after a pause")
	player.health = player.max_health * 0.15
	player.health_changed.emit(player.health, player.max_health)
	await _frames(5)
	var low_alpha: float = hud_fb.vignette.modulate.a
	player.health = player.max_health
	player.health_changed.emit(player.health, player.max_health)
	await _seconds(0.6)
	_check(low_alpha > 0.35 and hud_fb.vignette.modulate.a < 0.05, "low on health, the screen's edge glows red (%.2f)" % low_alpha)

	# --- the end of a fight
	var felled_before: Dictionary = Game.felled.duplicate()  # the tests mustn't mark your save
	await _reset(4.0, &"hunter_axe")
	player.blood = player.max_blood
	player.request(&"skill")
	await _seconds(0.8)
	var hud = main.get_node("HUD")
	var buffed: bool = hud.buff_label.text != ""
	player.health = 0.0
	player._die()
	_check(buffed and hud.buff_label.text == "", "dying clears the buff readout")
	golem._die()  # e.g. a Moonlight Wave still in the air
	await _seconds(2.6)
	_check(hud.banner_label.text == "YOU DIED", "only the first ending gets a banner (%s)" % hud.banner_label.text)
	main.pause()
	_check(get_tree().paused and main.menus.current() == &"pause", "the pause menu opens after the fight is over")
	main.resume()
	_check(not Game.felled.has(&"golem") or felled_before.has(&"golem"), "a boss that falls after you've died isn't marked felled")
	Game.felled = felled_before
	Game.save_settings()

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
	_check(menus.current() == &"boss_select", "Fight opens the boss select")
	menus._choose_boss(0)  # the golem, already in the arena: no reload
	await _frames(2)
	_check(menus.current() == &"loadout", "picking the boss already in the arena opens the loadout")
	menus.back()
	_check(menus.current() == &"boss_select", "back from the loadout returns to the boss select")
	menus._choose_boss(0)
	await _frames(2)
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
	# --- the online menus: host from the title, see yourself in the lobby, leave
	menus.hide_all()
	menus.show_title()
	menus.online_pressed.emit()
	await _frames(2)
	var at_online: bool = menus.current() == &"online"
	m2._on_host_requested("Tester", 24790)
	await _frames(5)
	_check(at_online and Net.active and Net.is_host() and menus.current() == &"lobby" and Net.roster.size() == 1,
		"Online co-op leads to hosting and a lobby with you in it")
	menus.lobby_leave_pressed.emit()
	await _frames(5)
	_check(not Net.active and menus.current() == &"online", "leaving the lobby ends the session and returns to the online screen")

	m2.queue_free()
	await _frames(2)
	var lone = load("res://scripts/menus.gd").new()
	add_child(lone)
	var to_title := [false]
	lone.title_requested.connect(func() -> void: to_title[0] = true)
	lone.show_loadout(0)  # as after a retry: nothing behind it
	lone.back()
	var at_select: bool = lone.current() == &"boss_select"
	lone.back()
	_check(at_select and to_title[0], "back from a loadout opened after a fight goes to the boss select, then the title")
	lone.queue_free()

	await _hunter_checks()
	await _executioner_checks()
	await _clockwork_checks()
	await _mode_checks()
	await _updater_checks()

	print("RESULT: %d failure(s)" % failures)
	get_tree().quit(failures)


# ------------------------------------------------------------------ the Clockwork Knight

var cw_main: Node3D
var cw: ClockworkKnight
var cp: Player


## The Clockwork Knight guarding at its spawn, the player `distance` from it (in front, or behind
## at its key), both whole.
func _creset(distance: float, behind := false) -> void:
	cw.ai_enabled = false
	cw.start_attack(&"Thrust")  # cancel whatever it was doing
	cw._enter(Golem.State.RECOVER)
	cw._recover_for = 999.0
	cw._in_critical = false
	cw._current = &""
	cw.force_chain = 0.0
	for hb in cw.hitboxes.values():
		hb.active = false
	cw.anim.play(&"Idle", 0.0)
	cw.global_position = Vector3(0, 0, -4)
	cw.velocity = Vector3.ZERO
	cw.rotation.y = PI
	cw.model.position = Vector3.ZERO
	cw.reset_fight()
	cw.tension = 0.0
	cp.equip(&"holy_sword")
	cp.health = cp.max_health
	cp.stamina = cp.max_stamina
	cp.bullets = cp.max_bullets
	cp._last_hit_token = -1
	cp._buffered = &""
	var fwd: Vector3 = cw._forward() * (-1.0 if behind else 1.0)
	for settle in 2:
		cp._enter(Player.State.MOVE)
		cp.velocity = Vector3.ZERO
		cp.global_position = cw.global_position + fwd * distance
		cp.model.rotation.y = atan2(fwd.x, fwd.z)
		cp.camera_rig.yaw.rotation.y = cp.model.rotation.y
		cp.reset_physics_interpolation()
		cw.reset_physics_interpolation()
		await _frames(8)


func _cw_frame(f: float) -> void:
	for i in 600:
		if cw.anim.current_animation_position * Golem.FPS >= f:
			return
		await _frames(1)


func _clockwork_checks() -> void:
	Game.boss_id = &"clockwork"
	Game.skip_title = false
	cw_main = load("res://scenes/main.tscn").instantiate()
	cw_main.start_menus = false
	add_child(cw_main)
	await _frames(5)
	cw = cw_main.boss as ClockworkKnight
	cp = cw_main.player
	_check(cw != null and cw_main.hud.boss_label.text == "The Clockwork Knight", "choosing the Clockwork Knight puts it in the arena")
	if cw == null:
		return
	cw.ai_enabled = false
	var keys := cw.hurtboxes.filter(func(h: Hurtbox) -> bool: return h.get_meta("tag", &"") == &"key")
	_check(cw.hurtboxes.size() == 13 and keys.size() == 1 and cw.hitboxes.size() == 6 and cw.hit_kind == &"metal",
		"it builds 13 hurtboxes (one its winding key) and 6 hitboxes, and rings like metal")

	# the shield: from in front, while it guards, a blow does a fraction and no poise damage
	await _creset(3.0)
	var chest: Hurtbox = cw.hurtboxes[0]
	var key: Hurtbox = keys[0]
	var blow := Hitbox.new()
	blow.damage = 20.0
	blow.poise_damage = 10.0
	blow.stagger = 1
	blow.source = cp
	add_child(blow)
	blow.global_position = cp.global_position + Vector3.UP
	var hp := cw.health
	var poise := cw.poise
	blow.token = 3001
	cw.take_hit(blow, chest)
	var front_dmg := hp - cw.health
	var front_poise := poise - cw.poise
	_check(cw.shield_up() and front_dmg <= 20.0 * cw.blocked_damage + 0.01 and front_poise == 0.0,
		"the tower shield blocks blows from in front: %.0f of 20 damage, no poise damage" % front_dmg)
	# the key: from behind it, a blow to the key does extra damage and shakes its poise
	await _creset(1.6, true)
	blow.global_position = cp.global_position + Vector3.UP
	hp = cw.health
	poise = cw.poise
	blow.token = 3002
	cw.take_hit(blow, key)
	_check(is_equal_approx(hp - cw.health, 30.0) and is_equal_approx(poise - cw.poise, 25.0),
		"striking the winding key does 1.5x damage (%.0f) and 2.5x poise damage (%.0f)" % [hp - cw.health, poise - cw.poise])
	blow.queue_free()
	# hit reactions: a heavy blow to the key makes it flinch, the shield knocked aside; a blocked one doesn't
	await _creset(1.6, true)
	var heavy := Hitbox.new()
	heavy.damage = 70.0
	heavy.poise_damage = 20.0
	heavy.stagger = 1
	heavy.source = cp
	add_child(heavy)
	heavy.global_position = cp.global_position + Vector3.UP
	heavy.token = 3101
	cw.take_hit(heavy, key)
	var key_flinch: bool = cw.state == Golem.State.FLINCH and not cw.shield_up()
	await _creset(3.0)
	heavy.global_position = cp.global_position + Vector3.UP
	heavy.token = 3102
	cw.take_hit(heavy, chest)
	_check(key_flinch and cw.state == Golem.State.RECOVER and cw.shield_up(),
		"a heavy blow to its key makes it flinch with its guard down; one on the shield doesn't")
	heavy.queue_free()
	# a real swing at the shield rebounds; from behind it lands
	await _creset(2.0)
	hp = cw.health
	cp.request(&"attack")
	var deflected := false
	for i in 60:
		await _frames(1)
		if cp.state == Player.State.STAGGER:
			deflected = true
	_check(deflected and hp - cw.health < 38.0 * 0.5, "a sword swung at the shield bounces off (%.0f damage)" % (hp - cw.health))
	await _creset(1.8, true)
	hp = cw.health
	cp.request(&"attack")
	await _seconds(0.8)
	_check(hp - cw.health >= 30.0 and cp.state != Player.State.STAGGER, "from behind, the same swing lands (%.0f)" % (hp - cw.health))

	# its moves land where they should
	for t in [[&"Thrust", 3.6, 1.6], [&"Sweep", 2.8, 1.8], [&"Bash", 2.0, 1.2], [&"Charge", 9.0, 2.6]]:
		await _creset(t[1])
		cw.start_attack(t[0])
		await _seconds(t[2])
		_check(cp.health < cp.max_health, "the %s lands from %.1f m (%.0f)" % [t[0], t[1], cp.max_health - cp.health])
	await _creset(2.0)
	cw.start_attack(&"Bash")
	await _seconds(0.9)
	_check(cp._stagger_anim == &"Knockdown", "the shield bash knocks you down")
	await _creset(3.0)
	cp.max_health = 10000.0
	cp.health = cp.max_health
	var cuts := [0]
	var on_hurt := func(v: float, _m: float) -> void: cuts[0] += 1
	cp.health_changed.connect(on_hurt)
	cw.start_attack(&"Triple")
	await _seconds(3.6)
	cp.health_changed.disconnect(on_hurt)
	cp.max_health = 100.0
	cp.health = cp.max_health
	_check(cuts[0] >= 2, "the three-cut combo can hit more than once (%d hits)" % cuts[0])

	# the parry: its sword's fuller and dial flare in the thrust's windup, and a shot then staggers it
	await _creset(4.5)
	cw.start_attack(&"Thrust")
	await _cw_frame(14.0)
	var tell := cw.glow_level()
	await _creset(4.5)
	cp.toggle_lock()
	cw.start_attack(&"Thrust")
	await _cw_frame(18.0 - cp.shoot_fire_at * 30.0)
	cp.request(&"shoot")
	await _seconds(0.4)
	_check(tell > 2.0 and cw.state == Golem.State.STAGGERED, "its tell flares in the thrust's windup, and a shot then parries it")
	cp.toggle_lock()

	# the key winds it up: faster when tight; a poise break unwinds it
	await _creset(5.0)
	var slack := cw._speed()
	cw.tension = 1.0
	var tight := cw._speed()
	cw._break_poise()
	_check(tight > slack * 1.25 and cw.tension == 0.0, "wound tight it moves faster (x%.2f); a poise break unwinds it" % (tight / slack))
	await _seconds(0.5)

	# phase two: the steam burst and the spin
	for t in [[&"Burst", 3.0, 2.0], [&"Spin", 2.6, 2.4]]:
		await _creset(t[1])
		cw.phase = 2
		cw.start_attack(t[0])
		await _seconds(t[2])
		_check(cp.health < cp.max_health, "phase two's %s catches you at %.1f m (%.0f)" % [t[0], t[1], cp.max_health - cp.health])

	# felled
	var felled_before: Dictionary = Game.felled.duplicate()
	await _creset(4.0)
	cw.health = 1.0
	cw._die()
	await _seconds(0.8)
	_check(cw.anim.current_animation == &"Death" and cw_main.phase == cw_main.Phase.OVER, "felled, it collapses and the fight is won")
	Game.felled = felled_before
	Game.save_settings()
	cw_main.queue_free()
	await _frames(3)
	Game.boss_id = &"golem"


# ------------------------------------------------------------------ the in-game updater

func _updater_checks() -> void:
	var U = Updater
	_check(U.is_newer("0.3.0", "0.2.9") and U.is_newer("0.10.0", "0.9.9") and U.is_newer("v1.0.0", "0.9.0")
			and not U.is_newer("0.2.0", "0.2.0") and not U.is_newer("0.1.0", "0.2.0") and not U.is_newer("0.3.0", "")
			and not U.is_newer("dev", "0.1.0"),
		"the updater compares versions number by number (0.10.0 beats 0.9.9), and ignores a build with none")
	var good := {"version": "0.4.0", "pck": "DarkbloodsoulsRing-v0.4.0.pck", "sha256": "a".repeat(64), "engine": "4.7.2"}
	var sneaky := good.duplicate()
	sneaky.pck = "../../evil.pck"
	var bad_hash := good.duplicate()
	bad_hash.sha256 = "abc"
	_check(U.valid_manifest(good) and not U.valid_manifest(sneaky) and not U.valid_manifest(bad_hash)
			and not U.valid_manifest("nope") and not U.valid_manifest({"version": "0.4.0"}),
		"it only trusts a complete manifest, with a plain pack file name and a full SHA-256")
	# which downloaded pack to start on
	var dir := "user://updater_check"
	DirAccess.make_dir_recursive_absolute(dir)
	var pck := dir + "/game.pck"
	var f := FileAccess.open(pck, FileAccess.WRITE)
	f.store_string("abc")
	f.close()
	var st := ConfigFile.new()
	st.set_value("pack", "file", pck)
	st.set_value("pack", "version", "0.4.0")
	var fresh: String = U.pack_to_start(st, "0.3.0")
	st.set_value("pack", "tried", "0.4.0")
	var failed: String = U.pack_to_start(st, "0.3.0")
	st.set_value("pack", "ok", "0.4.0")
	var confirmed: String = U.pack_to_start(st, "0.3.0")
	var older: String = U.pack_to_start(st, "0.5.0")
	_check(fresh == pck and failed == "" and confirmed == pck and older == "",
		"a newer pack is started; one that was tried and never confirmed is skipped; a newer exe ignores an older pack")
	_check(U.file_sha256(pck) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
		"it checks a download's SHA-256")
	DirAccess.remove_absolute(pck)
	DirAccess.remove_absolute(dir)
	_check(U.status == U.Status.OFF and not U.checks_allowed() and U.engine_version() == "4.7.2",
		"in development and in tests it never checks (status OFF), and knows its engine (%s)" % U.engine_version())


# ------------------------------------------------------------------ fight modes and the boss rush

func _mode_main(boss: StringName, mode: StringName, rush := false) -> Node3D:
	Game.boss_id = boss
	Game.mode = mode
	Game.rush = rush
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	m.start_menus = false
	add_child(m)
	await _frames(5)
	m.boss.ai_enabled = false
	return m


func _mode_checks() -> void:
	var felled_before: Dictionary = Game.felled.duplicate()  # the tests mustn't mark your save
	# Nightmare: tougher, harder-hitting, and into phase two as soon as it wakes
	var nm := await _mode_main(&"golem", &"nightmare")
	var g: Golem = nm.boss
	var fist: float = g.hitboxes[&"fist_l"].damage / float(g.hitbox_defs[&"fist_l"].damage)
	_check(g.nightmare and is_equal_approx(g.max_health, 1300.0 * Golem.NIGHTMARE_HEALTH) and is_equal_approx(fist, Golem.NIGHTMARE_DAMAGE),
		"nightmare: the golem has 35%% more health (%.0f) and hits 30%% harder (x%.2f)" % [g.max_health, fist])
	var streams: int = Music._streams.size()
	var looping: bool = Music._streams.values().all(func(st: AudioStreamWAV) -> bool: return st.loop_mode == AudioStreamWAV.LOOP_FORWARD)
	g._awaken()
	g.ai_enabled = true
	var theme: StringName = Music.current
	await _seconds(3.0)
	_check(g.phase == 2, "nightmare: it goes into phase two as soon as it wakes")
	_check(streams == 9 and looping and theme == &"golem" and Music.intense,
		"music: nine looping stems; the boss's theme starts as it wakes, its phase-two layer with phase two (%s)" % theme)
	g.health = 1.0
	g._die()
	await _frames(2)
	_check(Music.current == &"", "music: the theme fades when the fight is won")
	nm.queue_free()
	await _frames(3)
	var nh := await _mode_main(&"hunter", &"nightmare")
	var h: Hunter = nh.boss
	_check(h.nightmare and h.damage_scale > 0.55 * 1.29, "nightmare: the Fallen Hunter hits harder too (x%.2f)" % (h.damage_scale / 0.55))
	nh.queue_free()
	await _frames(3)
	# Unhealing: no flasks
	var nu := await _mode_main(&"golem", &"unhealing")
	var refused := [&""]
	nu.player.refused.connect(func(r: StringName) -> void: refused[0] = r)
	nu.player.request(&"drink")
	_check(nu.player.flasks == 0 and nu.player.max_flasks == 0 and refused[0] == &"flasks", "unhealing: no flasks, and a drink is refused")
	# the boss select: a card for the rush, and the mode switch
	nu.menus.show_boss_select(0)
	var cards: int = nu.menus._boss_buttons.size()
	Game.mode = &"normal"
	nu.menus.cycle_mode()
	_check(cards == BossData.ORDER.size() + 1 and Game.mode == &"nightmare" and "Nightmare" in nu.menus._mode_button.text,
		"the boss select has a boss rush card and a mode switch (%d cards, %s)" % [cards, Game.mode])
	nu.queue_free()
	await _frames(3)
	# Boss Rush: one boss after another; health comes back between them, flasks don't
	var nr := await _mode_main(&"hunter", &"normal", true)
	var first_boss: StringName = nr.boss_id
	var seen := [first_boss]
	var carried := true
	var why := ""
	for i in BossData.ORDER.size():
		var b: Node3D = nr.boss
		nr.player.flasks = 2
		nr.player.health = 30.0
		b.health = 1.0
		b._die()
		if i == BossData.ORDER.size() - 1:
			break
		await _seconds(nr.RUSH_BREATHER + 0.05)  # right as the next one stands, before it can land a blow
		seen.append(nr.boss_id)
		carried = carried and nr.player.health == nr.player.max_health and nr.player.flasks == 2
		if not carried and why == "":
			why = "after %s: hp %.0f/%.0f, flasks %d" % [nr.boss_id, nr.player.health, nr.player.max_health, nr.player.flasks]
		nr.boss.ai_enabled = false
	await _seconds(0.5)
	_check(first_boss == BossData.ORDER[0] and seen == Array(BossData.ORDER), "the boss rush runs every boss in order %s" % str(seen))
	_check(carried, "between rush bosses your health comes back, but your flasks don't %s" % why)
	_check(nr.phase == nr.Phase.OVER and Game.felled.has(&"rush"), "felling the last one wins the rush, and marks it")
	nr.queue_free()
	await _frames(3)
	Game.felled = felled_before
	Game.save_settings()
	Game.mode = &"normal"
	Game.rush = false
	Game.boss_id = &"golem"


# ------------------------------------------------------------------ the Fallen Hunter

var hunter_main: Node3D
var hunter: Hunter
var hp: Player  # the player in the Hunter's arena


func _hunter_checks() -> void:
	Game.boss_id = &"hunter"
	Game.skip_title = false
	hunter_main = load("res://scenes/main.tscn").instantiate()
	hunter_main.start_menus = false
	add_child(hunter_main)
	await _frames(5)
	hunter = hunter_main.get_node_or_null("Hunter")
	hp = hunter_main.player
	_check(hunter != null and not hunter_main.has_node("Golem") and hunter_main.boss == hunter,
		"choosing the Fallen Hunter puts it in the arena instead of the golem")
	if hunter == null:
		return
	_check(hunter_main.hud.boss_label.text == "The Fallen Hunter", "the boss bar names the Hunter")
	hunter.ai_enabled = false
	hunter.rng.seed = 11
	var felled_before: Dictionary = Game.felled.duplicate()  # the tests mustn't mark your save
	hunter._wake()
	await _frames(30)
	_check(hunter_main.hud.boss_title.text == "The Fallen Hunter" and hunter_main.hud.boss_title.modulate.a > 0.5,
		"when it wakes, its name crosses the screen")

	# --- your hits: a flinch, but never a stunlock (melee checks stand 1.5 m apart: a knight is
	# a much smaller target than the golem, and the cleaver reaches about 1.7 m)
	await _hreset(1.5)
	hp.request(&"attack")
	await _seconds(0.45)
	_check(hunter.health < hunter.max_health and hunter._flinches.size() == 1,
		"a light hit lands and makes it flinch (%.0f)" % (hunter.max_health - hunter.health))
	await _hreset(4.0)
	var fake := Hitbox.new()
	fake.damage = 5.0
	fake.stagger = 1
	fake.source = hp
	add_child(fake)
	fake.global_position = hunter.global_position + Vector3(0, 1, 1)
	var flinched := 0
	for i in 3:
		fake.token = 1000 + i
		hunter._enter(Player.State.MOVE)
		hunter.take_hit(fake, hunter.hurtbox)
		if hunter.state == Player.State.STAGGER:
			flinched += 1
	_check(flinched == 2 and hunter._buffered == &"roll", "a third quick hit doesn't flinch it: it slips away (%d flinches)" % flinched)
	fake.queue_free()

	# --- poise break and a critical hit
	await _hreset(1.5)
	hunter.poise = 1.0
	hunter._poise_wait = 10.0  # no refilling while the swing winds up
	hp.request(&"attack")
	await _seconds(0.8)  # the blade lands ~0.25 s in; the critical window opens 0.3 s into the kneel
	_check(hunter._kneeling and hunter.crit_open(), "out of poise, it drops to one knee, open to a critical hit")
	var before_crit := hunter.health
	hp.request(&"attack")
	await _frames(2)
	_check(hp.state == Player.State.CRITICAL, "an attack press next to it starts a critical hit")
	await _seconds(1.5)
	_check(before_crit - hunter.health >= hp.critical_damage - 1.0, "the critical hit lands (%.0f)" % (before_crit - hunter.health))
	await _seconds(1.5)
	_check(not hunter._kneeling and hunter.state == Player.State.MOVE, "then it gets back up")

	# --- gun parries, both ways
	await _hreset(5.0)
	_hunter_awake()
	hp.toggle_lock()
	var parried := [false]
	hunter.parried.connect(func() -> void: parried[0] = true)
	hunter._hold_heavy_until = hunter._clock + 1.0  # a charged heavy: a long windup
	hunter.request(&"heavy")
	await _seconds(0.15)
	var visor_tell: float = hunter._visor_light.light_energy
	hp.request(&"shoot")
	await _seconds(0.4)
	_check(parried[0] and hunter._kneeling, "a shot in its attack's windup parries it")
	_check(visor_tell > hunter._visor_energy * 2.0, "its visor flares while it can be parried (%.1f)" % visor_tell)
	_lock_player(false)
	await _hreset(6.0)
	hunter.flasks = 1
	hunter.request(&"drink")
	await _frames(4)
	_check(hunter.state == Player.State.DRINK and hunter.in_parry_window(), "its drink is a parry window too")
	await _hreset(2.5)
	Input.action_press("heavy_attack")
	hp.request(&"heavy")
	await _seconds(0.2)
	hp.on_shot(hunter, 2.5)
	Input.action_release("heavy_attack")
	_check(hp.state == Player.State.STAGGER, "its shot in your attack's windup staggers you")

	# --- its attacks and its gun land
	await _hreset(1.5)
	_hunter_awake()
	hunter.request(&"attack")
	await _seconds(0.6)
	var lost := hp.max_health - hp.health
	_check(lost > 0.0 and lost < 25.0, "its light attack hits you, scaled down (%.1f)" % lost)
	await _hreset(6.0)
	_hunter_awake()
	hunter.request(&"shoot")
	await _seconds(0.5)
	_check(hp.health < hp.max_health and hunter.bullets == hunter.max_bullets - 1, "its gun hits you (%.1f)" % (hp.max_health - hp.health))

	# --- the AI: a free fight against a player who keeps swinging
	await _hreset(2.5)
	hunter.ai_enabled = true
	var dodges := 0
	var swings := 0
	var last_state := hunter.state
	var last_swing := hunter._swing_id
	for i in 60 * 14:
		await _frames(1)
		if hunter.state != last_state and hunter.state in [Player.State.QUICKSTEP, Player.State.ROLL, Player.State.BACKSTEP]:
			dodges += 1
		last_state = hunter.state
		if hunter._swing_id != last_swing:
			swings += hunter._swing_id - last_swing
			last_swing = hunter._swing_id
		if i % 45 == 0:
			hp.health = hp.max_health  # keep the player standing
			hunter.health = hunter.max_health  # and the Hunter in phase one
			if hp.state == Player.State.MOVE and hunter.global_position.distance_to(hp.global_position) < 2.2:
				hp.model.rotation.y = atan2(-(hunter.global_position - hp.global_position).x, -(hunter.global_position - hp.global_position).z)
				hp.request(&"attack")
	hunter.ai_enabled = false
	_check(swings >= 4 and dodges >= 2, "in a free fight it attacks and dodges (%d swings, %d dodges)" % [swings, dodges])

	# --- low on health, it drinks; at half, it frenzies
	await _hreset(8.0)
	hunter.phase = 2  # past the frenzy, so it goes straight to the flask
	hunter.health = hunter.max_health * 0.25
	hunter.flasks = 2
	hunter.ai_enabled = true
	await _seconds(2.0)
	hunter.ai_enabled = false
	_check(hunter.flasks == 1 and hunter.health > hunter.max_health * 0.25, "low on health with room to breathe, it drinks")
	await _hreset(8.0)
	hunter.health = hunter.max_health * 0.55
	var phased := [0]
	hunter.phase_changed.connect(func(n: int) -> void: phased[0] = n)
	var cut := Hitbox.new()
	cut.damage = hunter.max_health * 0.1
	cut.stagger = 0
	cut.token = 4242
	add_child(cut)
	cut.global_position = hunter.global_position + Vector3(0, 1, 1)
	hunter.ai_enabled = true
	hunter.take_hit(cut, hunter.hurtbox)
	await _seconds(1.5)
	hunter.ai_enabled = false
	cut.queue_free()
	_check(phased[0] == 2 and hunter._buff.get("damage", 1.0) > 1.0, "at half health it roars into a frenzy that hits harder")

	# --- its death ends the fight
	await _hreset(1.5)
	hunter.health = 1.0
	hp.request(&"attack")
	await _seconds(0.6)
	_check(not hunter.is_alive() and not hunter.is_in_group("lock_target") and hunter_main.phase == hunter_main.Phase.OVER,
		"felling it ends the fight")
	_check(Game.felled.has(&"hunter"), "felling a boss marks it on the boss select")
	Game.felled = felled_before
	Game.save_settings()
	hunter_main.queue_free()
	await _frames(3)
	Game.boss_id = &"golem"


# ------------------------------------------------------------------ the Hollow Executioner

var exec_main: Node3D
var ex: Executioner
var xp: Player  # the player in its arena


func _executioner_checks() -> void:
	Game.boss_id = &"executioner"
	Game.skip_title = false
	exec_main = load("res://scenes/main.tscn").instantiate()
	exec_main.start_menus = false
	add_child(exec_main)
	await _frames(5)
	ex = exec_main.get_node_or_null("Executioner")
	xp = exec_main.player
	_check(ex != null and exec_main.boss == ex and exec_main.hud.boss_label.text == "The Hollow Executioner",
		"choosing the Hollow Executioner puts it in the arena, named on the boss bar")
	if ex == null:
		return
	ex.ai_enabled = false
	_check(ex.hurtboxes.size() == 12 and ex.hitboxes.size() == 6 and ex.hit_kind == &"metal",
		"it builds its 12 hurtboxes and 6 hitboxes, and rings like iron when struck")

	# a sword swung from 1.8 m reaches it (it's tall and lean, so its hurtboxes are generous)
	for d in [1.8, 2.2]:
		await _xreset(d)
		var hp: float = ex.health
		xp.request(&"attack")
		await _seconds(0.7)
		_check(ex.health < hp, "a sword swing from %.1f m lands on it (%.0f)" % [d, hp - ex.health])

	# the overhead: a tell while it can be parried, a slam that knocks you down
	await _xreset(3.0)
	ex.start_attack(&"Overhead")
	await _until_frame(32.0)
	var tell := ex.glow_level()
	await _seconds(1.2)
	_check(tell > 2.0 and xp.health < xp.max_health, "the overhead flares its tell, then lands (%.0f)" % (xp.max_health - xp.health))
	await _xreset(4.0)
	_lock_x(true)
	ex.start_attack(&"Overhead")
	await _until_frame(30.0 - xp.shoot_fire_at * 30.0)
	xp.request(&"shoot")
	await _seconds(0.4)
	_check(ex.state == Golem.State.STAGGERED, "a shot in the overhead's tell parries it")

	# the feint: no tell during the raise, so a shot there does nothing; then the real swing
	await _xreset(4.0)
	_lock_x(true)
	ex.start_attack(&"Feint")
	await _until_frame(36.0)
	var raise_glow := ex.glow_level()
	xp.request(&"shoot")
	await _seconds(0.3)
	var not_parried: bool = ex.state == Golem.State.ATTACK
	await _until_frame(46.0)
	var real_glow := ex.glow_level()
	_check(raise_glow < 1.2 and not_parried and real_glow > 2.0,
		"the feint shows no tell during its raise (a shot there does nothing), only before the real swing")
	await _xreset(4.0)
	_lock_x(true)
	ex.start_attack(&"Feint")
	await _until_frame(47.0 - xp.shoot_fire_at * 30.0)
	xp.request(&"shoot")
	await _seconds(0.4)
	_check(ex.state == Golem.State.STAGGERED, "a shot in the feint's real tell parries it")
	await _xreset(3.0)
	ex.start_attack(&"Feint")
	await _seconds(2.4)
	_check(xp.health < xp.max_health, "the feint's sweep lands on a knight who stood still (%.0f)" % (xp.max_health - xp.health))
	var calm := ex._weight(&"Feint", 1.0, 3.0)
	ex.on_shot(xp, 30.0)  # a shot from too far to parry: it still notices
	_check(calm == 1.0 and ex._weight(&"Feint", 1.0, 3.0) > 3.0, "having been shot at, it feints more")

	# the sweep and the kick
	await _xreset(3.2)
	ex.start_attack(&"Sweep")
	await _seconds(1.8)
	_check(xp.health < xp.max_health, "the sweep lands (%.0f)" % (xp.max_health - xp.health))
	await _xreset(1.6)
	ex.start_attack(&"Kick")
	await _seconds(0.8)
	_check(xp.state == Player.State.STAGGER and xp._stagger_anim == &"Knockdown", "the kick knocks down a knight standing on its toes")

	# phase two: the chain spin reaches far, but not everywhere
	await _xreset(6.5)
	ex.phase = 2
	ex.start_attack(&"ChainSpin")
	await _seconds(1.2)
	var flying: bool = ex._chain_root.visible
	await _seconds(2.6)
	_check(flying and xp.health < xp.max_health, "the chain spin flings the axe out and catches a knight 6.5 m away")
	await _xreset(10.5)
	ex.phase = 2
	ex.start_attack(&"ChainSpin")
	await _seconds(4.4)
	_check(xp.health == xp.max_health and not ex._chain_root.visible, "beyond the chain's reach you're safe, and the axe comes back")

	# the mark (co-op): it hunts one knight, who takes more from it, until a poise break
	await _xreset(3.0)
	var ally: Player = load("res://scenes/player.tscn").instantiate()
	ally.name = "Ally"
	ally.input_enabled = false
	exec_main.add_child(ally)
	exec_main.players.append(ally)
	exec_main._bind_party()
	ally.global_position = Vector3(3, 0, 2)
	ex.set_target(xp)
	ex._next_mark = 0.0
	ex.ai_enabled = true
	await _frames(2)
	ex.ai_enabled = false
	_check(ex.marked == xp and xp.marked and xp.damage_taken_mult > 1.4 and xp._mark_sigil.visible and exec_main.hud.mark_label.visible,
		"with two knights, it marks one for execution, and that knight's HUD says so")
	ex._enter(Golem.State.RECOVER)
	ex.start_attack(&"Overhead")
	await _seconds(1.6)
	var marked_damage := xp.max_health - xp.health
	ex._break_poise()
	await _frames(2)
	_check(marked_damage > 46.0 * 1.4 and ex.marked == null and xp.damage_taken_mult == 1.0 and not xp._mark_sigil.visible
			and not exec_main.hud.mark_label.visible,
		"the marked knight takes more (%.0f), and a poise break ends the mark" % marked_damage)
	exec_main.players.erase(ally)
	ally.queue_free()
	exec_main._bind_party()

	# felled
	var felled_before: Dictionary = Game.felled.duplicate()
	await _xreset(3.0)
	ex.health = 1.0
	ex._die()
	await _seconds(0.8)
	_check(ex.anim.current_animation == &"Death" and exec_main.phase == exec_main.Phase.OVER, "felled, it topples and the fight is won")
	Game.felled = felled_before
	Game.save_settings()
	exec_main.queue_free()
	await _frames(3)
	Game.boss_id = &"golem"


## The Executioner idle at its spawn, the player `distance` in front of it and facing it, both whole.
func _xreset(distance: float) -> void:
	ex.ai_enabled = false
	ex.start_attack(&"Overhead")  # cancel whatever it was doing
	ex._enter(Golem.State.RECOVER)
	ex._recover_for = 999.0
	ex._in_critical = false
	ex._current = &""
	ex.force_chain = 0.0
	for hb in ex.hitboxes.values():
		hb.active = false
	ex.anim.play(&"Idle", 0.0)
	ex.global_position = Vector3(0, 0, -4)
	ex.velocity = Vector3.ZERO
	ex.rotation.y = PI
	ex.model.position = Vector3.ZERO
	ex.reset_fight()
	ex._shot_at = -100.0
	if ex.marked:
		ex._set_mark(null)
	_lock_x(false)
	xp.equip(&"holy_sword")
	xp.health = xp.max_health
	xp.stamina = xp.max_stamina
	xp.bullets = xp.max_bullets
	xp._last_hit_token = -1
	xp._buffered = &""
	for settle in 2:
		xp._enter(Player.State.MOVE)
		xp.velocity = Vector3.ZERO
		xp.global_position = ex.global_position + ex._forward() * distance
		xp.model.rotation.y = atan2(ex._forward().x, ex._forward().z)
		xp.camera_rig.yaw.rotation.y = xp.model.rotation.y
		xp.reset_physics_interpolation()
		ex.reset_physics_interpolation()
		await _frames(8)


func _until_frame(f: float) -> void:
	for i in 600:
		if ex.anim.current_animation_position * 30.0 >= f:
			return
		await get_tree().physics_frame


func _lock_x(on: bool) -> void:
	if (xp.lock_target != null) != on:
		xp.toggle_lock()


## Both knights back in a known state, the player `distance` in front of the Hunter, facing it.
func _hreset(distance: float) -> void:
	hunter.ai_enabled = false
	for h in [hunter, hp]:
		h._enter(Player.State.MOVE)
		h.velocity = Vector3.ZERO
		h.health = h.max_health
		h.rally = 0.0
		h.stamina = h.max_stamina
		h.bullets = h.max_bullets
		h.blood = 0.0
		h._buffered = &""
		h._last_hit_token = -1
		h.sword_hitbox.active = false
	hp.equip(&"saw_cleaver")
	hunter.equip(hunter.weapon_id)
	hunter._end_buff()
	hunter.phase = 1
	hunter._phase_pending = false
	hunter.poise = hunter.max_poise
	hunter._kneeling = false
	hunter._in_critical = false
	hunter._flinches.clear()
	hunter._combo_left = 0
	hunter._hold_heavy_until = 0.0
	hunter._dodge_until = 0.0
	hunter.flasks = 0
	_lock_player(false)
	hunter._set_lock(null)
	hp._roll_held = -1.0
	hp._sprinting = false
	# place them, let any leftover motion settle, then place them again: a knight still drifting
	# from the last check can end up a few centimetres out of the cleaver's reach
	for settle in 2:
		hunter.global_position = Vector3(0, 0, -4)
		hunter.model.rotation.y = PI
		hp.global_position = Vector3(0, 0, -4 + distance)
		hp.model.rotation.y = 0.0
		hp.camera_rig.yaw.rotation.y = 0.0
		for h in [hunter, hp]:
			h.velocity = Vector3.ZERO
			h._knockback = Vector3.ZERO
			h.reset_physics_interpolation()
		await _frames(8)


func _hunter_awake() -> void:
	hunter._awake = true
	hunter._set_lock(hp)


func _lock_player(on: bool) -> void:
	if (hp.lock_target != null) != on:
		hp.toggle_lock()


func _lock(on: bool) -> void:
	if (player.lock_target != null) != on:
		player.toggle_lock()


func _roll_forward() -> void:
	Input.action_press("move_forward")
	player.request(&"roll")
	await _frames(2)
	Input.action_release("move_forward")


## Press `action` every few frames and return the animation of each new swing, up to `count` of them.
func _swings(action: StringName, count: int) -> Array:
	var out := []
	var token: int = player.sword_hitbox.token if player.state == Player.State.ATTACK else -1  # not the swing in progress
	for i in 60 * 6:
		if i % 6 == 0:
			player.request(action)
		await _frames(1)
		if player.state == Player.State.ATTACK and player.sword_hitbox.token != token:
			token = player.sword_hitbox.token
			out.append(player._anim_name)
			if out.size() >= count:
				break
	return out


func _reset_golem_only() -> void:
	golem.anim.play(&"Idle", 0.0)
	golem._enter(Golem.State.RECOVER)
	golem._recover_for = 999.0
	player._enter(Player.State.MOVE)
	await _frames(10)


func _reset(distance: float, weapon_id := &"saw_cleaver", form := 0, behind := false) -> void:
	golem.start_attack(&"Slam")  # cancel whatever it was doing
	golem._enter(Golem.State.RECOVER)
	golem._recover_for = 999.0
	golem._in_critical = false
	golem._current = &""
	golem.ai_enabled = false
	golem.force_chain = -1.0
	for hb in golem.hitboxes.values():
		hb.active = false
	golem.anim.play(&"Idle", 0.0)
	golem.global_position = golem_home
	golem.velocity = Vector3.ZERO
	golem.rotation.y = PI
	golem.model.position = Vector3.ZERO  # a hit's recoil may still be easing back
	golem.reset_physics_interpolation()
	golem.reset_fight()
	player.equip(weapon_id)
	if form == 1:
		player._set_form(1)
	player.health = player.max_health
	player.rally = 0.0
	player.stamina = player.max_stamina
	player.flasks = player.max_flasks
	player.bullets = player.max_bullets
	player.blood = 0.0
	player._end_buff()
	player._buffered = &""
	player._last_hit_token = -1
	player._enter(Player.State.MOVE)
	player.velocity = Vector3.ZERO
	player.global_position = golem.global_position + golem._forward() * distance * (-1.0 if behind else 1.0)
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
