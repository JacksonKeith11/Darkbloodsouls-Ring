extends Node
## Headless combat checks. Run from the project folder:
##   godot --headless --fixed-fps 60 res://tests/combat_test.tscn
## Exits with the number of failures (0 = all passed).

var main: Node3D
var player: Player
var golem: Golem
var failures := 0
## Where the golem starts. _reset() puts it back here: the free fight leaves it wherever its
## (random) AI took it, and a check placed relative to it could end up past the arena wall.
var golem_home: Vector3


func _ready() -> void:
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

	# --- the end of a fight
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

	m2.queue_free()
	await _frames(2)
	var lone = load("res://scripts/menus.gd").new()
	add_child(lone)
	var to_title := [false]
	lone.title_requested.connect(func() -> void: to_title[0] = true)
	lone.show_loadout(0)  # as after a retry: nothing behind it
	lone.back()
	_check(to_title[0], "back from a loadout opened after a fight goes to the title")
	lone.queue_free()

	print("RESULT: %d failure(s)" % failures)
	get_tree().quit(failures)


func _lock(on: bool) -> void:
	if (player.lock_target != null) != on:
		player.toggle_lock()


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
