class_name RelayPeer
extends MultiplayerPeerExtension
## Online co-op through the relay on jacksonfkeith.com, so nobody has to forward a port: every
## player connects out to the relay over a WebSocket, and it passes the game's packets along.
## To Godot's multiplayer this is just another peer, shaped like ENet with a server: the host is
## peer 1 and sees every client; a client sees only the host, which relays between clients
## (SceneMultiplayer's server relay). The relay's side is app/gamerelay in the website's repo.
##
## Protocol (see that repo's app/gamerelay/relay.py): a JSON hello ({"op": "host"} or
## {"op": "join", "code": ...}), then binary frames. The host's frames start with an int32
## target (a client, 0 for all, -id for all but one); the host receives each client's packet
## with the sender's id in front. The relay tells the host when clients come and go, and tells
## clients when the room closes.

## Once the relay has answered: the room's code (host) or the error that turned us away.
signal room_ready(code: String)
signal refused(reason: String)

const PROTOCOL := 1
const GAME := "darkbloodsouls"

var code := ""
var error := ""
var _ws := WebSocketPeer.new()
var _hello := {}
var _sent_hello := false
var _hosting := false
var _id := 0
var _status := CONNECTION_DISCONNECTED
var _target := 0
var _incoming: Array = []  # [sender id, PackedByteArray]
var _peers := {}
var _mode := TRANSFER_MODE_RELIABLE
var _channel := 0
var _refusing := false
## Events held back until Godot's multiplayer is listening (Net hands this peer over only
## once the relay has answered; see Net._process).
var _held: Array[int] = []


## Open a room on the relay at `url` (wss://...). room_ready gives its code.
func host_room(url: String) -> Error:
	_hosting = true
	_hello = {"op": "host", "game": GAME, "v": PROTOCOL}
	return _open(url)


## Join the room with this code.
func join_room(url: String, room_code: String) -> Error:
	_hosting = false
	_hello = {"op": "join", "game": GAME, "code": room_code.strip_edges().to_upper(), "v": PROTOCOL}
	return _open(url)


func is_hosting() -> bool:
	return _hosting


func _open(url: String) -> Error:
	_ws.inbound_buffer_size = 1 << 20
	_ws.outbound_buffer_size = 1 << 20
	_ws.max_queued_packets = 4096
	var err := _ws.connect_to_url(url)
	if err == OK:
		_status = CONNECTION_CONNECTING
	return err


# ------------------------------------------------------------------ MultiplayerPeer

func _poll() -> void:
	for id in _held:
		peer_connected.emit(id)
	_held.clear()
	_ws.poll()
	var ready := _ws.get_ready_state()
	if ready == WebSocketPeer.STATE_OPEN and not _sent_hello:
		_sent_hello = true
		_ws.send_text(JSON.stringify(_hello))
	while _ws.get_available_packet_count() > 0:
		var packet := _ws.get_packet()
		if _ws.was_string_packet():
			_on_message(packet.get_string_from_utf8())
		elif _hosting:
			if packet.size() >= 4:
				_incoming.append([packet.decode_s32(0), packet.slice(4)])
		else:
			_incoming.append([1, packet])
	if ready == WebSocketPeer.STATE_CLOSED and _status != CONNECTION_DISCONNECTED:
		_drop_everyone()


func _on_message(text: String) -> void:
	var msg = JSON.parse_string(text)
	if not msg is Dictionary:
		return
	match String(msg.get("op", "")):
		"hosted":
			_id = 1
			code = String(msg.get("code", ""))
			_status = CONNECTION_CONNECTED
			room_ready.emit(code)
		"joined":
			_id = int(msg.get("id", 0))
			_status = CONNECTION_CONNECTED
			_peers[1] = true
			_held.append(1)
		"peer":
			var id := int(msg.get("id", 0))
			if id > 1 and not _refusing:
				_peers[id] = true
				peer_connected.emit(id)
		"left":
			var id := int(msg.get("id", 0))
			if _peers.erase(id):
				peer_disconnected.emit(id)
		"error":
			error = String(msg.get("msg", "The relay refused."))
			refused.emit(error)
			_ws.close()
		"closed":
			_ws.close()


func _drop_everyone() -> void:
	for id in _peers.keys():
		peer_disconnected.emit(id)
	_peers.clear()
	_incoming.clear()
	_status = CONNECTION_DISCONNECTED


func _get_available_packet_count() -> int:
	return _incoming.size()


func _get_packet_script() -> PackedByteArray:
	if _incoming.is_empty():
		return PackedByteArray()
	return _incoming.pop_front()[1]


func _get_packet_peer() -> int:
	return _incoming[0][0] if not _incoming.is_empty() else 0


func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _status != CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	if _hosting:
		var frame := PackedByteArray()
		frame.resize(4)
		frame.encode_s32(0, _target)
		frame.append_array(buffer)
		return _ws.put_packet(frame)
	return _ws.put_packet(buffer)  # a client's packets always go to the host


func _get_max_packet_size() -> int:
	return 64 * 1024 - 4


func _get_packet_channel() -> int:
	return 0


func _get_packet_mode() -> TransferMode:
	return TRANSFER_MODE_RELIABLE  # it's a WebSocket: everything arrives, in order


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _set_transfer_mode(mode: TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> TransferMode:
	return _mode


func _set_target_peer(peer: int) -> void:
	_target = peer


func _get_unique_id() -> int:
	return _id


func _is_server() -> bool:
	return _hosting


func _is_server_relay_supported() -> bool:
	return true


func _get_connection_status() -> ConnectionStatus:
	return _status


func _close() -> void:
	_ws.close()
	_drop_everyone()


func _disconnect_peer(peer: int, _force: bool) -> void:
	if _hosting and _peers.has(peer):
		_ws.send_text(JSON.stringify({"op": "kick", "id": peer}))
		_peers.erase(peer)
		peer_disconnected.emit(peer)


func _set_refuse_new_connections(enable: bool) -> void:
	_refusing = enable


func _is_refusing_new_connections() -> bool:
	return _refusing
