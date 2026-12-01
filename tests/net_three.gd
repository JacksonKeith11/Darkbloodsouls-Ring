extends Node
## Three knights online: a host and two clients (run by tools/net-test.sh). What one client does
## reaches the other through the host (Godot's server relay), on either transport. Each process
## runs this scene with `-- host`, `-- client` or `-- client` again (add `relay` for the relay).
## The client with the lower peer id walks and is watched; the other backsteps and is watched.

var PORT := int(OS.get_environment("DBR_PORT")) if OS.get_environment("DBR_PORT") != "" else 24712

var role := "host"
var failures := 0
var main: Node3D
var _reports := {}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0] if args.size() > 0 else "host"
	Game.boss_id = &"golem"
	Net.load_fight = func() -> void: _spawn_main.call_deferred()
	var relay := "relay" in args
	if role == "host":
		Net.my_name = "Host"
		if relay:
			Net.host_relay()
			await _until(func() -> bool: return Net.relay_code != "", 10.0)
			var f := FileAccess.open(OS.get_environment("DBR_CODE_FILE"), FileAccess.WRITE)
			f.store_string(Net.relay_code)
			f.close()
		else:
			Net.host(PORT)
		_check(await _until(func() -> bool: return Net.roster.size() == 3, 25.0), "two clients join")
		Net.start_fight()
		_check(await _until(func() -> bool: return Net.live and main != null, 15.0), "all three load in")
		await _frames(5)
		main.boss.ai_enabled = false
		_check(main.players.size() == 3, "the host has three knights")
		await _until(func() -> bool: return _reports.keys().filter(func(k: String) -> bool: return k.begins_with("done_")).size() >= 2, 30.0)
	else:
		Net.my_name = "Guest"
		if relay:
			var code_file := OS.get_environment("DBR_CODE_FILE")
			await _until(func() -> bool: return FileAccess.file_exists(code_file) and FileAccess.get_file_as_string(code_file).length() == 4, 15.0)
			Net.join_relay(FileAccess.get_file_as_string(code_file))
		else:
			await _seconds(1.0)
			Net.join("127.0.0.1", PORT)
		_check(await _until(func() -> bool: return Net.live and main != null, 30.0), "this client loads in")
		await _seconds(0.5)
		var ids: Array = Net.roster.keys().filter(func(id: int) -> bool: return id != 1)
		ids.sort()
		var other: int = ids[1] if ids[0] == Net.my_id() else ids[0]
		var other_knight: Player = main.get_node_or_null("Knight_%d" % other)
		_check(main.players.size() == 3 and other_knight != null and other_knight.net_puppet, "it sees the other client's knight")
		if Net.my_id() == ids[0]:
			# walk; the other client checks where this knight ended up
			Input.action_press("move_forward")
			await _seconds(1.0)
			Input.action_release("move_forward")
			await _seconds(0.3)
			_report.rpc("walked", main.player.global_position)
			_check(await _until(func() -> bool: return other_knight.state == Player.State.BACKSTEP, 8.0),
				"the other client's backstep reaches this one through the host")
		else:
			await _until(func() -> bool: return _reports.has("walked"), 8.0)
			await _seconds(0.6)
			var walked: Vector3 = _reports.get("walked", Vector3(999, 0, 0))
			_check(other_knight.global_position.distance_to(walked) < 0.6,
				"the other client's walk reaches this one through the host (%.2f m off)" % other_knight.global_position.distance_to(walked))
			main.player.request(&"roll")
		await _seconds(1.0)
		_report.rpc("done_%d" % Net.my_id(), true)
		await _seconds(1.0)
	print("RESULT: %d failure(s)" % failures)
	Net.leave()
	await _frames(10)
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


@rpc("any_peer", "reliable")
func _report(key: String, value: Variant) -> void:
	_reports[key] = value


func _until(cond: Callable, timeout: float) -> bool:
	for i in int(timeout * 60.0):
		if cond.call():
			return true
		await get_tree().physics_frame
	return cond.call()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + "[" + role + " " + str(Net.my_id()) + "] " + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _seconds(t: float) -> void:
	await _frames(int(round(t * 60.0)))
