extends Node3D
## The arena and the flow around the fight: title screen (the camera circles the arena)
## → boss select → loadout → fight, with a pause menu, and a retry that goes straight back
## to the loadout. The arena itself is built by arena.gd.
##
## The golem stands in main.tscn; when another boss is chosen (Game.boss_id), it's swapped
## for that boss's scene before anything binds to it. Choosing a different boss reloads the
## scene straight to the loadout.
##
## Every knight in the fight is in `players` (one in single player; `player` is the one this
## machine controls). The boss picks its targets from that list, and its health scales with
## its length. The fight is lost when every knight is down and won when the boss falls; a
## knight who falls while others fight on watches through a teammate's camera.
##
## Online (Net.active), the title's Online co-op button leads to hosting or joining and a
## lobby; when the host starts, every machine reloads into the fight, builds a knight for
## each player in the roster (its own is `player`, renamed Knight_<peer id>; the others are
## replicas), links them and the boss (KnightNet, BossNet), and waits for everyone before
## the fight begins. Retrying is the host's call. See docs/online.md.

enum Phase { TITLE, LOADOUT, FIGHT, OVER }

## Off: skip the menus and fight straight away with the last weapon picked (the tests).
@export var start_menus := true

var phase := Phase.FIGHT
var _can_retry := false
## This arena was built for an online fight (not just the menus with a lobby open).
var _online_fight := false

@onready var hud = $HUD
@onready var menus = $Menus
@onready var player: Player = $Player
## Every knight in the fight, this machine's first.
var players: Array[Player] = []
## The boss of this fight (the Golem, or whichever BossData entry Game.boss_id names).
var boss: Node3D
var boss_id := &"golem"
## A boss rush (Game.rush, offline): which boss of BossData.ORDER is up, and where they stand.
var rush_stage := 0
var _boss_home := Vector3.ZERO
@onready var camera_rig: CameraRig = $CameraRig


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	Updater.confirm_started()  # running on a downloaded update, and it got this far: keep it
	if Net.active:
		Game.rush = false  # the rush is offline only
	if Game.rush:
		Game.boss_id = BossData.ORDER[0]
	_boss_home = $Golem.position
	boss = _spawn_boss()
	players = [player]
	Game.local_player = player
	var online_fight := Net.active and Net.in_fight
	_online_fight = online_fight
	if online_fight:
		_setup_online()
	_apply_mode()
	_bind_party()
	hud.bind_boss(boss)
	_bind_music(boss)
	hud.bind_party(players)
	hud.retry_ready.connect(func() -> void: _can_retry = true)
	boss.died.connect(_on_boss_died)
	Net.session_ended.connect(_on_session_ended)
	Net.roster_changed.connect(_on_roster_changed)
	menus.start_pressed.connect(_to_boss_select)
	menus.boss_chosen.connect(_on_boss_chosen)
	menus.loadout_chosen.connect(_on_loadout_chosen)
	menus.resume_pressed.connect(resume)
	menus.restart_pressed.connect(_restart.bind(true))
	menus.quit_to_title_pressed.connect(_restart.bind(false))
	menus.title_requested.connect(_restart.bind(false))
	menus.online_pressed.connect(func() -> void: menus.show_online())
	menus.host_requested.connect(_on_host_requested)
	menus.join_requested.connect(_on_join_requested)
	menus.relay_host_requested.connect(_on_relay_host_requested)
	menus.relay_join_requested.connect(_on_relay_join_requested)
	menus.lobby_weapon_pressed.connect(func() -> void: menus.show_loadout(Game.weapon_index))
	menus.lobby_boss_pressed.connect(_on_lobby_boss)
	menus.lobby_mode_pressed.connect(func() -> void:
		var i := (BossData.MODE_ORDER.find(Net.mode) + 1) % BossData.MODE_ORDER.size()
		Net.set_mode(BossData.MODE_ORDER[i]))
	menus.lobby_start_pressed.connect(func() -> void: Net.start_fight())
	menus.lobby_leave_pressed.connect(func() -> void: Net.leave())
	if online_fight:
		_wait_for_everyone()
		return
	if not start_menus:
		_begin_fight()
		return
	# hold the fight until a weapon is chosen
	player.input_enabled = false
	boss.ai_enabled = false
	_set_mouse(false)
	if Game.skip_title:
		_to_loadout()
	else:
		phase = Phase.TITLE
		Music.play(&"title")
		hud.visible = false
		camera_rig.cinematic = true
		menus.show_title()
		if Game.notice != "":
			menus.show_notice(Game.notice)
			Game.notice = ""


## Extra boss health per knight beyond the first.
const BOSS_HEALTH_PER_KNIGHT := 0.75
## Where each online slot's knight starts (slot 0 is the host, where the single player stands).
const SLOT_POSITIONS: Array[Vector3] = [Vector3(0, 0, 9), Vector3(2.4, 0, 9.6), Vector3(-2.4, 0, 9.6), Vector3(0, 0, 11)]

## Swap the golem for the chosen boss, standing where it stood and facing the player.
func _spawn_boss() -> Node3D:
	var golem: Node3D = $Golem
	var id: StringName = Game.boss_id if BossData.BOSSES.has(Game.boss_id) else &"golem"
	if id == &"golem":
		return golem
	boss_id = id
	var b: Node3D = load(BossData.BOSSES[id].scene).instantiate()
	b.name = String(id).capitalize()
	b.position = golem.position
	if "target" in b:
		b.target = player
	remove_child(golem)
	golem.queue_free()
	add_child(b)
	if b is Player:
		b.model.rotation.y = PI  # knights turn their model, not their body (player.gd)
		b.reset_physics_interpolation()
	return b


## The boss's theme starts when it wakes, and its phase-two layer comes in with phase two.
func _bind_music(b: Node3D) -> void:
	var track: StringName = BossData.BOSSES.get(boss_id, {}).get("music", &"")
	b.awakened.connect(func() -> void:
		if phase == Phase.FIGHT:
			Music.play(track)
			Music.set_intensity(b.phase == 2))
	b.phase_changed.connect(func(n: int) -> void:
		if phase == Phase.FIGHT and Music.current == track:
			Music.set_intensity(n == 2))


## The fight mode (Game.mode, shared online): Nightmare toughens the boss, Unhealing takes the flasks.
func _apply_mode() -> void:
	match Game.mode:
		&"nightmare":
			if boss.has_method("apply_nightmare"):
				boss.apply_nightmare()
		&"unhealing":
			for k in players:
				k.max_flasks = 0
				k.flasks = 0
				k.flasks_changed.emit(0)


## The boss fell: the fight is won, or in a boss rush, the next one comes.
func _on_boss_died() -> void:
	if Game.rush and rush_stage < BossData.ORDER.size() - 1 and phase == Phase.FIGHT:
		_next_rush_boss()
	else:
		_end_fight(true)


## Boss rush: a breath, then the next boss stands where the last one did. The knights get their
## health back; their flasks stay as they are. A tween rather than an awaited timer, so a reload
## mid-wait can't run it on a freed scene.
func _next_rush_boss() -> void:
	rush_stage += 1
	hud.show_interlude("GREAT ENEMY FELLED", "%d of %d" % [rush_stage, BossData.ORDER.size()])
	var t := create_tween()
	t.tween_interval(RUSH_BREATHER)
	t.tween_callback(func() -> void:
		if phase != Phase.FIGHT:
			return
		var old := boss
		var id: StringName = BossData.ORDER[rush_stage]
		var b: Node3D = load(BossData.BOSSES[id].scene).instantiate()
		b.name = String(id).capitalize()
		b.position = _boss_home
		if "target" in b:
			b.target = player
		add_child(b)
		if b is Player:
			b.model.rotation.y = PI
			b.reset_physics_interpolation()
		boss = b
		boss_id = id
		for k in players:
			if k.lock_target == old:
				k.lock_target = null
			k.health = k.max_health
			k.rally = 0.0
			k.health_changed.emit(k.health, k.max_health)
			k.rally_changed.emit(0.0)
		old.queue_free()
		_apply_mode()
		_bind_party()
		hud.bind_boss(boss)
		_bind_music(boss)
		boss.died.connect(_on_boss_died)
		boss.ai_enabled = true)


## Seconds between one boss of a rush falling and the next standing.
const RUSH_BREATHER := 4.0


## Hand the party to the boss and scale its health to it. Call again when the party changes.
func _bind_party() -> void:
	for k in players:
		if not k.has_meta("in_party"):
			k.set_meta("in_party", true)
			k.died.connect(_on_knight_died.bind(k))
	boss.players = players
	if boss.target == null or not players.has(boss.target):
		if boss is Golem:
			boss.set_target(players[0])
		else:
			boss.target = players[0]
	if not boss.has_meta("base_health"):
		boss.set_meta("base_health", boss.max_health)
	var scaled: float = boss.get_meta("base_health") * (1.0 + BOSS_HEALTH_PER_KNIGHT * (players.size() - 1))
	boss.health = boss.health / maxf(boss.max_health, 1.0) * scaled
	boss.max_health = scaled
	boss.health_changed.emit(boss.health, boss.max_health)


func _on_knight_died(k: Player) -> void:
	var standing := players.filter(func(p: Player) -> bool: return is_instance_valid(p) and p.is_alive())
	if standing.is_empty():
		_end_fight(false)
	elif k == camera_rig.player:
		camera_rig.player = standing[0]  # watch a teammate fight on


## The first ending counts: a boss felled after the last knight fell doesn't.
func _end_fight(victory: bool) -> void:
	if phase == Phase.OVER:
		return
	phase = Phase.OVER
	Music.stop()
	if victory:
		Game.mark_felled(BossData.felled_key(&"rush" if Game.rush else boss_id, Game.mode))
	hud.show_outcome(victory)


func _to_boss_select() -> void:
	phase = Phase.LOADOUT
	hud.visible = false
	menus.show_boss_select(BossData.index_of(boss_id))


## Same boss: on to the loadout. Another boss: reload the arena with it, straight to the loadout.
## The card after the bosses is the boss rush, which starts from the first boss.
func _on_boss_chosen(index: int) -> void:
	var rush := index >= BossData.ORDER.size()
	var id: StringName = BossData.ORDER[0] if rush else BossData.ORDER[index]
	if id == boss_id and rush == Game.rush and rush_stage == 0:
		_to_loadout()
		return
	Game.rush = rush
	Game.boss_id = id
	Game.skip_title = true
	get_tree().paused = false
	get_tree().reload_current_scene()


func _to_loadout() -> void:
	phase = Phase.LOADOUT
	Music.play(&"title")
	hud.visible = false
	menus.show_loadout(Game.weapon_index)


func _on_loadout_chosen(index: int) -> void:
	if Net.active and not Net.in_fight:
		Net.set_weapon(index)  # a pick in the lobby
		menus.show_lobby()
		return
	Game.weapon_index = index
	Game.skip_title = true
	player.equip(WeaponData.ORDER[index])
	_begin_fight()
	# a beat before control returns, so the confirming press doesn't also roll or attack
	player.input_enabled = false
	await get_tree().create_timer(0.2).timeout
	player.input_enabled = true


func _begin_fight() -> void:
	phase = Phase.FIGHT
	if Music.current == &"title":
		Music.stop()  # quiet in the arena until the boss wakes
	hud.visible = true
	camera_rig.cinematic = false
	boss.ai_enabled = not boss.net_puppet  # a replica follows the host's boss
	player.input_enabled = true
	_set_mouse(true)


## Works after the fight has ended too, so there's a way to the title or out of the game.
## Online the world can't stop: the menu opens, and your knight stands still while it's up.
func pause() -> void:
	if phase not in [Phase.FIGHT, Phase.OVER] or get_tree().paused or menus.is_open():
		return
	if Net.active:
		player.input_enabled = false
	else:
		get_tree().paused = true
	_set_mouse(false)
	menus.show_pause(Net.active, Net.is_host())


func resume() -> void:
	menus.hide_all()
	get_tree().paused = false
	if Net.active and phase == Phase.FIGHT:
		player.input_enabled = true
	_set_mouse(true)


func _restart(to_loadout: bool) -> void:
	if Net.active:
		if to_loadout and Net.is_host():
			Net.start_fight()  # everyone again
			return
		if not to_loadout:
			Net.leave()  # quitting to the title leaves the session (session_ended reloads)
		return
	Game.skip_title = to_loadout
	get_tree().paused = false
	get_tree().reload_current_scene()


func _set_mouse(captured: bool) -> void:
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and phase in [Phase.FIGHT, Phase.OVER]:
		pause()
		get_viewport().set_input_as_handled()
	elif _can_retry and (event.is_action_pressed("attack") or event.is_action_pressed("roll")) and not menus.is_open():
		_restart(true)


func _notification(what: int) -> void:
	# alt-tabbing away mid-fight pauses
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and phase in [Phase.FIGHT, Phase.OVER] and DisplayServer.get_name() != "headless":
		pause()


# ------------------------------------------------------------------ online (see docs/online.md)

## Build the party from the roster: this machine's knight and a replica of everyone else's,
## each in its slot's place and colour, all linked; and link the boss.
func _setup_online() -> void:
	var me := Net.my_id()
	for id in _sorted_ids():
		var k: Player = player
		if id != me:
			k = load("res://scenes/player.tscn").instantiate()
			k.input_enabled = false
			add_child(k)
			players.append(k)
		k.name = "Knight_%d" % id
		var slot := Net.slot_of(id)
		k.equip(WeaponData.ORDER[clampi(int(Net.roster[id].weapon), 0, WeaponData.ORDER.size() - 1)])
		k.global_position = SLOT_POSITIONS[slot % SLOT_POSITIONS.size()]
		k.model.rotation.y = 0.0
		k.reset_physics_interpolation()
		k.set_cloth_colour(Net.SLOT_COLOURS[slot % Net.SLOT_COLOURS.size()])
		if id != me:
			k.show_name_tag(Net.name_of(id), Net.SLOT_COLOURS[slot % Net.SLOT_COLOURS.size()])
		KnightNet.new().setup(k, id)
	camera_rig.global_position = player.global_position + Vector3.UP * camera_rig.follow_height
	BossNet.new().setup(boss)
	if boss is Hunter:
		KnightNet.new().setup(boss, 1)


func _sorted_ids() -> Array:
	var ids := Net.roster.keys()
	ids.sort()
	return ids


## Hold everything until every machine has built the arena, then fight.
func _wait_for_everyone() -> void:
	phase = Phase.LOADOUT
	player.input_enabled = false
	boss.ai_enabled = false
	hud.visible = true
	hud.show_waiting(true)
	hud.set_prompt("Attack or roll to fight again  ·  Pause for the menu" if Net.is_host()
		else "Waiting for the host to start again  ·  Pause for the menu")
	Net.all_loaded.connect(func() -> void:
		hud.show_waiting(false)
		_begin_fight(), CONNECT_ONE_SHOT)
	Net.report_loaded()


## Someone left mid-fight: their knight goes (and the boss rescales and retargets).
func _on_roster_changed() -> void:
	if Net.in_fight:
		for k in players.duplicate():
			var id := String(k.name).trim_prefix("Knight_").to_int()
			if k != player and not Net.roster.has(id):
				players.erase(k)
				hud.unbind_knight(k)
				k.queue_free()
		_bind_party()
	elif menus.current() in [&"online", &"lobby"] and Net.roster.has(Net.my_id()):
		menus.show_lobby()


func _on_host_requested(knight_name: String, port: int) -> void:
	Net.my_name = knight_name
	var err := Net.host(port)
	if err != OK:
		menus.set_online_status("Couldn't host on port %d (%s)." % [port, error_string(err)])
		return
	menus.show_lobby()


func _on_join_requested(knight_name: String, address: String, port: int) -> void:
	Net.my_name = knight_name
	var err := Net.join(address, port)
	menus.set_online_status("Connecting to %s:%d..." % [address, port] if err == OK
		else "Couldn't connect to %s:%d (%s)." % [address, port, error_string(err)])


func _on_relay_host_requested(knight_name: String) -> void:
	Net.my_name = knight_name
	var err := Net.host_relay()
	menus.set_online_status("Opening a room on the relay..." if err == OK else "Couldn't reach the relay (%s)." % error_string(err))


func _on_relay_join_requested(knight_name: String, room_code: String) -> void:
	if room_code.strip_edges().length() != 4:
		menus.set_online_status("A room code is four letters.")
		return
	Net.my_name = knight_name
	var err := Net.join_relay(room_code)
	menus.set_online_status("Joining room %s..." % room_code.strip_edges().to_upper() if err == OK
		else "Couldn't reach the relay (%s)." % error_string(err))


func _on_lobby_boss() -> void:
	var i := (BossData.index_of(Net.boss_id) + 1) % BossData.ORDER.size()
	Net.set_boss(BossData.ORDER[i])


## The session is over (you left, the host left, or the connection failed). From a fight,
## back to the title with the reason; from the menus, back to the online screen.
func _on_session_ended(reason: String) -> void:
	if _online_fight:
		Game.notice = reason
		Game.skip_title = false
		get_tree().paused = false
		get_tree().reload_current_scene()
	else:
		menus.show_online()
		menus.set_online_status(reason)
