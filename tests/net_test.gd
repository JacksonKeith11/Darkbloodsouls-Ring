extends Node
## Online co-op checks: a real host and a real client on this machine, over ENet on localhost.
## Run both with tools/net-test.sh [golem|hunter|executioner|clockwork] (about a minute each). Each process runs
## this scene with `-- host <boss>` or `-- client <boss>`, prints PASS/FAIL lines and exits
## with its failure count. They run in real time (no --fixed-fps): two free-running headless
## processes would simulate at different speeds, while the network runs at wall-clock pace.
## The two keep in step with checkpoints (_mark / _wait_peer) sent over the same connection.
## Add `relay` to go through a relay instead of a direct connection: DBR_RELAY_URL names it (a
## local copy of the website's app/gamerelay) and DBR_CODE_FILE is where the host leaves the room
## code for the client (tools/net-test.sh --relay sets both).
## With `-- host <boss> shots <dir>` under a display, the host also saves a screenshot of the
## fight (both knights, the name tag, the teammate's bar).

## DBR_PORT overrides it, so tools/net-test.sh can run every boss's round at once.
var PORT := int(OS.get_environment("DBR_PORT")) if OS.get_environment("DBR_PORT") != "" else 24711

var role := "host"
var boss_id := &"golem"
var failures := 0
var main: Node3D
var _peer_at := 0
var _reports := {}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0] if args.size() > 0 else "host"
	boss_id = StringName(args[1]) if args.size() > 1 else &"golem"
	Game.boss_id = &"golem"
	Net.load_fight = func() -> void: _spawn_main.call_deferred()
	if role == "host":
		await _host()
	else:
		await _client()
	print("RESULT: %d failure(s)" % failures)
	await _frames(30)
	get_tree().quit(failures)


func _spawn_main() -> void:
	if main:
		remove_child(main)
		main.free()
	main = load("res://scenes/main.tscn").instantiate()
	main.start_menus = false
	add_child(main)
	# the session ending (the host leaving first) would reload the scene, which here is this test
	Net.session_ended.disconnect(main._on_session_ended)


# ------------------------------------------------------------------ the host

func _host() -> void:
	Net.my_name = "Host"
	if "relay" in OS.get_cmdline_user_args():
		_check(Net.host_relay() == OK, "hosting through the relay starts")
		_check(await _until(func() -> bool: return Net.relay_code != "", 10.0), "the relay gives the room a code (%s)" % Net.relay_code)
		var f := FileAccess.open(OS.get_environment("DBR_CODE_FILE"), FileAccess.WRITE)
		f.store_string(Net.relay_code)
		f.close()
	else:
		_check(Net.host(PORT) == OK, "hosting starts")
	_check(await _until(func() -> bool: return Net.roster.size() == 2, 20.0), "a client joins the lobby")
	Net.set_boss(boss_id)
	Net.start_fight()
	_check(await _until(func() -> bool: return Net.live and main != null, 15.0), "everyone loads in and the fight goes live")
	await _frames(10)
	var cid: int = Net.roster.keys().filter(func(id: int) -> bool: return id != 1)[0]
	var replica: Player = main.get_node_or_null("Knight_%d" % cid)
	_check(main.players.size() == 2 and replica != null and replica.net_puppet and not main.player.net_puppet,
		"the host has its knight and a replica of the client's")
	var b: Node3D = main.boss
	b.ai_enabled = false
	_check(not b.net_puppet and b.max_health > b.get_meta("base_health"), "the host's boss is the real one, scaled for two")
	await _mark(1)

	# the client walks: its replica here follows
	await _wait_peer(2)
	await _seconds(0.6)
	await _shot("online_fight")
	var reported: Vector3 = _reports.get("client_pos", Vector3(999, 0, 0))
	_check(_reports.has("client_pos") and replica.global_position.distance_to(reported) < 0.6,
		"the client's knight moves on the host's screen (%.2f m off)" % replica.global_position.distance_to(reported))

	# a move replays: the host backsteps, the client should see it
	main.player.request(&"roll")
	await _mark(3)
	await _wait_peer(4)

	if b is Golem:  # the golem, or the Executioner (a Golem underneath)
		await _host_golem(b, replica)
	else:
		await _host_hunter(b, replica)

	# the client leaves: its knight goes
	await _mark(20)
	_check(await _until(func() -> bool: return main.players.size() == 1 and not main.has_node("Knight_%d" % cid), 10.0),
		"when the client leaves, its knight leaves the host's arena")


## The golem's round, and the Executioner's: the same messages, its overhead for the slam, and its mark.
func _host_golem(g: Golem, replica: Player) -> void:
	# the client hits the golem: the host's golem takes it
	await _wait_peer(5)
	await _seconds(1.2)
	var dealt := g.max_health - g.health
	_check(dealt > 0.0, "the client's hit lands on the host's golem (%.0f)" % dealt)
	await _mark(6)
	# the golem slams the client: judged on the client, seen here through its health
	await _wait_peer(7)
	g.set_target(replica)
	if g is Executioner:
		g._set_mark(replica)  # marked first: the client should see it, and take more
	g.start_attack(_slam(g))
	await _seconds(2.6)
	_check(replica.health < replica.max_health, "the slam's damage shows on the client's knight here (%.0f)" % replica.health)
	await _mark(8)
	# a poise break and the client's critical hit
	await _wait_peer(9)
	# a heavy blow makes it flinch; the client should see it
	g._enter(Golem.State.RECOVER)
	g._flinch_cd = 0.0
	g._try_flinch(replica.global_position)
	await _seconds(0.9)
	var before := g.health
	g._break_poise()
	await _mark(10)
	await _wait_peer(11)
	await _seconds(0.6)
	_check(before - g.health >= 279.0, "the client's critical hit lands on the host's golem (%.0f)" % (before - g.health))
	# felled
	await _seconds(2.5)
	g.health = 1.0
	g._die()
	await _seconds(0.5)
	_check(main.phase == main.Phase.OVER, "felling the golem ends the fight on the host")
	await _mark(12)
	await _wait_peer(13)


func _host_hunter(h: Hunter, replica: Player) -> void:
	# move the host's knight away, so the Hunter goes after the client
	main.player.global_position = Vector3(8, 0, 14)
	main.player.reset_physics_interpolation()
	await _wait_peer(5)
	h.rng.seed = 5
	h.ai_enabled = true
	await _mark(6)
	await _wait_peer(7)  # the client fought it for a while
	h.ai_enabled = false
	_check(h.health < h.max_health, "the client's hits land on the host's Hunter (%.0f)" % (h.max_health - h.health))
	await _seconds(0.3)
	var reported_hp: float = _reports.get("client_hp", -1.0)
	_check(absf(replica.health - reported_hp) < 0.5, "the client's knight's health matches on the host (%.0f here, %.0f there)" % [replica.health, reported_hp])
	await _mark(8)
	await _wait_peer(9)


# ------------------------------------------------------------------ the client

func _client() -> void:
	Net.my_name = "Guest"
	if "relay" in OS.get_cmdline_user_args():
		var code_file := OS.get_environment("DBR_CODE_FILE")
		_check(await _until(func() -> bool: return FileAccess.file_exists(code_file) and FileAccess.get_file_as_string(code_file).length() == 4, 15.0),
			"the host's room code arrives")
		_check(Net.join_relay(FileAccess.get_file_as_string(code_file)) == OK, "joining through the relay starts")
	else:
		await _seconds(1.0)  # give the host a moment to open the port
		_check(Net.join("127.0.0.1", PORT) == OK, "joining starts")
	_check(await _until(func() -> bool: return Net.roster.has(Net.my_id()), 20.0), "the host's roster arrives with this player in it")
	_check(await _until(func() -> bool: return Net.live and main != null, 20.0), "the fight loads and goes live")
	await _wait_peer(1)
	var me: Player = main.player
	var host_replica: Player = main.get_node_or_null("Knight_1")
	_check(me.name == "Knight_%d" % Net.my_id() and host_replica != null and host_replica.net_puppet and main.boss.net_puppet,
		"the client has its knight, a replica of the host's, and a replica of the boss")

	# walk forward for a second, then say where this knight ended up
	Input.action_press("move_forward")
	await _seconds(1.0)
	Input.action_release("move_forward")
	await _seconds(0.3)
	_report.rpc("client_pos", me.global_position)
	await _mark(2)

	await _wait_peer(3)
	_check(await _until(func() -> bool: return host_replica.state == Player.State.BACKSTEP, 1.5),
		"the host's backstep replays on the client")
	await _mark(4)

	if main.boss is Golem:
		await _client_golem(me)
	else:
		await _client_hunter(me)

	await _wait_peer(20)
	Net.leave()


func _client_golem(me: Player) -> void:
	var g: Golem = main.boss
	_place_in_front(me, g, 1.8)  # 2.2 m is at the very edge of the cleaver's reach against its idle pose
	await _seconds(0.3)
	me.request(&"attack")
	await _seconds(0.5)
	await _mark(5)
	await _wait_peer(6)
	_check(g.health < g.max_health, "the host's golem reports the damage back (%.0f)" % (g.max_health - g.health))
	_place_in_front(me, g, 2.8)
	await _mark(7)
	await _seconds(2.6)
	_check(me.health < me.max_health, "the host's %s hits this knight, judged here (%.0f)" % [_slam(g), me.health])
	if g is Executioner:
		_check(me.marked and me.damage_taken_mult > 1.4 and main.hud.mark_label.visible,
			"the host's Executioner marks this knight, and its HUD says so")
	await _wait_peer(8)
	me.health = me.max_health
	me._enter(Player.State.MOVE)
	_place_in_front(me, g, g.crit_distance - 0.1)
	await _mark(9)
	_check(await _until(func() -> bool: return String(g.anim.current_animation).begins_with("Flinch"), 1.5),
		"the host's boss flinches here too")
	await _wait_peer(10)
	_check(await _until(func() -> bool: return g.crit_open(), 2.0), "the host's poise break kneels the golem here, open to a critical hit")
	if g is Executioner:
		_check(await _until(func() -> bool: return not me.marked and not main.hud.mark_label.visible, 1.0),
			"the poise break ends the mark here too")
	me.request(&"attack")
	await _frames(3)
	_check(me.state == Player.State.CRITICAL, "a critical hit starts on the client")
	await _seconds(1.6)
	await _mark(11)
	await _wait_peer(12)
	_check(await _until(func() -> bool: return main.phase == main.Phase.OVER and not g.is_alive(), 3.0),
		"the golem falls on the client too, and the fight is won")
	await _mark(13)


func _client_hunter(me: Player) -> void:
	var h: Hunter = main.boss
	_place_in_front(me, h, 2.4)
	await _mark(5)
	await _wait_peer(6)
	var swings := 0
	var hurt := [0]
	me.health_changed.connect(func(v: float, _m: float) -> void:
		if v < me.max_health:
			hurt[0] += 1)
	var last := h.state
	for i in 60 * 12:
		await _frames(1)
		if h.state == Player.State.ATTACK and last != Player.State.ATTACK:
			swings += 1
		last = h.state
		if me.health < me.max_health * 0.5:
			me.health = me.max_health  # keep standing (the hits were counted above)
		if i % 40 == 0 and me.state == Player.State.MOVE and h.state != Player.State.DEAD:
			_place_in_front(me, h, 1.4)  # step in and swing
			me.request(&"attack")
	_check(swings >= 2, "the host's Hunter attacks on the client's screen (%d swings)" % swings)
	_check(hurt[0] > 0, "its blows land on this knight, judged here (%d hits)" % hurt[0])
	_report.rpc("client_hp", me.health)
	await _mark(7)
	await _wait_peer(8)
	await _mark(9)


func _slam(g: Golem) -> StringName:
	if g is Executioner:
		return &"Overhead"
	if g is ClockworkKnight:
		return &"Thrust"
	return &"Slam"


func _place_in_front(k: Player, b: Node3D, dist: float) -> void:
	var fwd: Vector3 = (b._forward() if b is Golem else b._facing())
	k.global_position = b.global_position + fwd * dist
	k.velocity = Vector3.ZERO
	var to := b.global_position - k.global_position
	k.model.rotation.y = atan2(-to.x, -to.z)
	k.camera_rig.yaw.rotation.y = k.model.rotation.y
	k.reset_physics_interpolation()


# ------------------------------------------------------------------ helpers

## A checkpoint: tell the other process this one has reached step n.
func _mark(n: int) -> void:
	_at.rpc(n)
	await _frames(1)


func _wait_peer(n: int) -> void:
	if not await _until(func() -> bool: return _peer_at >= n, 30.0):
		_check(false, "the other process reached step %d" % n)


@rpc("any_peer", "reliable")
func _at(n: int) -> void:
	_peer_at = maxi(_peer_at, n)


@rpc("any_peer", "reliable")
func _report(key: String, value: Variant) -> void:
	_reports[key] = value


func _until(cond: Callable, timeout: float) -> bool:
	var frames := int(timeout * 60.0)
	for i in frames:
		if cond.call():
			return true
		await get_tree().physics_frame
	return cond.call()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + "[" + role + "] " + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _seconds(t: float) -> void:
	await _frames(int(round(t * 60.0)))


func _shot(shot_name: String) -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("shots")
	if i < 0 or i + 1 >= args.size() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(args[i + 1] + "/" + shot_name + ".png")
