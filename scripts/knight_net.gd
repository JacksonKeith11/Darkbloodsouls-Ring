class_name KnightNet
extends Node
## Online, a knight's link to the other machines. Its owner (the player whose knight it is,
## or the host for the Fallen Hunter) sends a snapshot 30 times a second (position, stick,
## buttons, state, health, weapon, lock: player.gd net_snapshot) and every move as it starts
## (action_started: attacks, dodges, drinks, shots, staggers, death). Everyone else's copy
## is a replica (`net_puppet`) that replays the moves with the same code, so animations,
## hitboxes, sounds and effects all happen the same way, and eases toward the snapshots.
## See docs/online.md.

const SEND_RATE := 1.0 / 30.0

var knight: Player
var owner_id := 1
var _send_left := 0.0


## Hang this on `k`, owned by peer `id` (main.gd does this for an online fight).
func setup(k: Player, id: int) -> void:
	knight = k
	owner_id = id
	name = "Net"
	k.add_child(self)
	set_multiplayer_authority(id)
	if is_mine():
		k.action_started.connect(_on_action)
	else:
		# another player's blows are reported by their own machine; the Hunter's land here
		k.make_puppet(k is Hunter)


func is_mine() -> bool:
	return owner_id == Net.my_id()


func _physics_process(delta: float) -> void:
	if not Net.live or not is_mine():
		return
	_send_left -= delta
	if _send_left <= 0.0:
		_send_left = SEND_RATE
		_snap.rpc(knight.net_snapshot())


func _on_action(kind: StringName, data: Dictionary) -> void:
	if Net.live:
		_act.rpc(kind, data)


@rpc("authority", "unreliable_ordered")
func _snap(d: Dictionary) -> void:
	knight.apply_snapshot(d)


@rpc("authority", "reliable")
func _act(kind: StringName, data: Dictionary) -> void:
	knight.apply_action(kind, data)
