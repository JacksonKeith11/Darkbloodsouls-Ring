extends Node
## Online co-op (autoload "Net"): hosting, joining, the lobby's roster, and getting everyone
## into the same fight. Built on Godot's high-level multiplayer over ENet (UDP). The host is
## peer 1 and owns the boss; every player owns their own knight. See docs/online.md.
##
##   Net.host()                 start a session (others join with this machine's IP address)
##   Net.join("1.2.3.4")        join one
##   Net.set_weapon(i)          your pick, shared with everyone through the roster
##   Net.start_fight(boss_id)   (host) everyone loads into the arena
##   Net.leave()                end it (if the host leaves, the session ends for everyone)
##
## A fight starts in two steps, so nobody's knight acts before everyone can see it: the host
## calls start_fight, every peer loads the arena (load_fight) and reports in, and when the
## last one has, the host says go (all_loaded) and `live` turns on.

signal roster_changed
signal session_ended(reason: String)
signal all_loaded

const PORT := 24680
const MAX_KNIGHTS := 4
## Each slot's cape colour (slot 0 is the host).
const SLOT_COLOURS: Array[Color] = [Color(0.48, 0.08, 0.07), Color(0.12, 0.22, 0.55), Color(0.12, 0.38, 0.16), Color(0.62, 0.46, 0.12)]

## True from host()/join() until the session ends.
var active := false
## Peer id -> {"name": String, "weapon": int (index into WeaponData.ORDER), "slot": int}.
var roster := {}
## The boss the host has picked (shared with the roster).
var boss_id := &"golem"
## Shown to others on your knight's name tag.
var my_name := "Knight"
## The arena is loaded for an online fight (stays on across retries).
var in_fight := false
## Everyone is in the arena: knights and bosses send their state.
var live := false
## How a fight gets loaded. The game reloads the scene; the network test swaps its own instance.
var load_fight: Callable = func() -> void: get_tree().reload_current_scene()
var _loaded := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_disconnected.connect(_on_peer_left)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: leave("Couldn't reach the host."))
	multiplayer.server_disconnected.connect(func() -> void: leave("The host ended the session."))


func is_host() -> bool:
	return active and multiplayer.is_server()


## This machine's peer id (1 when hosting, or offline).
func my_id() -> int:
	return multiplayer.get_unique_id() if active else 1


func host(port := PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_KNIGHTS - 1)
	if err != OK:
		push_warning("Net: couldn't host on port %d (%s)" % [port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	active = true
	roster = {1: {"name": my_name, "weapon": Game.weapon_index, "slot": 0}}
	boss_id = Game.boss_id
	roster_changed.emit()
	return OK


func join(address: String, port := PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		push_warning("Net: couldn't connect to %s:%d (%s)" % [address, port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	active = true
	roster = {}
	return OK


func leave(reason := "") -> void:
	if not active:
		return
	active = false
	live = false
	in_fight = false
	roster = {}
	_loaded.clear()
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if reason != "":
		push_warning("Net: " + reason)
	session_ended.emit(reason)


## Your weapon pick, for your knight in the next fight.
func set_weapon(index: int) -> void:
	Game.weapon_index = index
	if is_host():
		roster[1].weapon = index
		_push_roster()
	elif active:
		_weapon.rpc_id(1, index)


## (Host) the boss for the next fight.
func set_boss(id: StringName) -> void:
	if is_host():
		boss_id = id
		_push_roster()


## (Host) everyone into the arena.
func start_fight() -> void:
	if is_host():
		_start.rpc(boss_id)


## Called by main.gd once this peer's arena is built.
func report_loaded() -> void:
	if is_host():
		_mark_loaded(1)
	else:
		_loaded_here.rpc_id(1)


func slot_of(id: int) -> int:
	return int(roster.get(id, {}).get("slot", 0))


func name_of(id: int) -> String:
	return String(roster.get(id, {}).get("name", "Knight"))


# ------------------------------------------------------------------ messages

func _on_connected() -> void:
	_hello.rpc_id(1, my_name, Game.weapon_index)


## (Host) a new peer says hello: give it a slot, or turn it away.
@rpc("any_peer", "reliable")
func _hello(peer_name: String, weapon: int) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if in_fight or roster.size() >= MAX_KNIGHTS:
		_refused.rpc_id(id, "The fight has already started." if in_fight else "The session is full.")
		return
	var used := roster.values().map(func(r: Dictionary) -> int: return r.slot)
	var slot := 0
	while slot in used:
		slot += 1
	roster[id] = {"name": peer_name.strip_edges().left(16) if peer_name.strip_edges() != "" else "Knight", "weapon": clampi(weapon, 0, WeaponData.ORDER.size() - 1), "slot": slot}
	_push_roster()


@rpc("authority", "reliable")
func _refused(reason: String) -> void:
	leave(reason)


@rpc("any_peer", "reliable")
func _weapon(index: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if is_host() and roster.has(id):
		roster[id].weapon = clampi(index, 0, WeaponData.ORDER.size() - 1)
		_push_roster()


func _push_roster() -> void:
	_set_roster.rpc(roster, boss_id)


@rpc("authority", "reliable", "call_local")
func _set_roster(r: Dictionary, boss: StringName) -> void:
	roster = r
	boss_id = boss
	roster_changed.emit()
	if is_host() and in_fight and not live:
		_check_loaded()  # someone left while the others were loading


@rpc("authority", "reliable", "call_local")
func _start(boss: StringName) -> void:
	Game.boss_id = boss
	Game.weapon_index = int(roster.get(my_id(), {}).get("weapon", Game.weapon_index))
	in_fight = true
	live = false
	_loaded.clear()
	load_fight.call()


@rpc("any_peer", "reliable")
func _loaded_here() -> void:
	if is_host():
		_mark_loaded(multiplayer.get_remote_sender_id())


func _mark_loaded(id: int) -> void:
	_loaded[id] = true
	_check_loaded()


func _check_loaded() -> void:
	for id in roster:
		if not _loaded.has(id):
			return
	_go.rpc()


@rpc("authority", "reliable", "call_local")
func _go() -> void:
	live = true
	all_loaded.emit()


func _on_peer_left(id: int) -> void:
	if is_host() and roster.has(id):
		roster.erase(id)
		_loaded.erase(id)
		_push_roster()
