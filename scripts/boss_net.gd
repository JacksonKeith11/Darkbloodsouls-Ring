class_name BossNet
extends Node
## Online, a boss's link to the other machines. The host's boss is the real one: its AI
## decides, its health and poise count. Everyone else has a replica (`net_puppet`) that's
## told what to do:
##   host -> all: attacks starting (the golem), waking, phase two, a poise break (the golem),
##     a critical hit's hold, death, and the golem's position and state 20 times a second.
##     The Fallen Hunter is a knight, so its moves and position travel by its KnightNet.
##   client -> host: hits on the boss (the attacker's machine decides they landed), gunshots
##     (the host decides if they parried), and a critical hit's begin, damage and end.
## See docs/online.md.

const SEND_RATE := 1.0 / 20.0

var boss: Node3D
var _send_left := 0.0


## Hang this on `b` (main.gd does this for an online fight).
func setup(b: Node3D) -> void:
	boss = b
	name = "BossNet"
	b.add_child(self)
	set_multiplayer_authority(1)
	b.net = self
	if Net.is_host():
		b.awakened.connect(func() -> void: _awaken.rpc())
		b.phase_changed.connect(func(n: int) -> void: _phase.rpc(n))
		b.died.connect(func() -> void: _died.rpc())
		if b is Golem:
			b.attack_started.connect(func(attack: StringName) -> void: _attack.rpc(attack))
			b.poise_broken.connect(func() -> void: _break.rpc())
			b.net_event.connect(func(kind: StringName, data: Variant) -> void: _event.rpc(kind, data))
	elif b is Golem:
		b.make_puppet()  # the Hunter is made a replica by its KnightNet


func _physics_process(delta: float) -> void:
	if not Net.live or not Net.is_host() or not boss is Golem:
		return
	_send_left -= delta
	if _send_left <= 0.0:
		_send_left = SEND_RATE
		_snap.rpc(boss.net_snapshot())


# ------------------------------------------------------------------ host -> everyone

@rpc("authority", "unreliable_ordered")
func _snap(d: Dictionary) -> void:
	boss.apply_snapshot(d)


@rpc("authority", "reliable")
func _attack(attack: StringName) -> void:
	boss.start_attack(attack)


@rpc("authority", "reliable")
func _awaken() -> void:
	boss.net_awaken()


@rpc("authority", "reliable")
func _phase(n: int) -> void:
	boss.net_phase(n)


@rpc("authority", "reliable")
func _break() -> void:
	boss._break_poise()


@rpc("authority", "reliable")
func _event(kind: StringName, data: Variant) -> void:
	boss.apply_net_event(kind, data)


@rpc("authority", "reliable")
func _died() -> void:
	boss._die()


## (Host) a critical hit has started or ended on the real boss: hold or release the replicas.
func broadcast_critical(begin: bool) -> void:
	if Net.is_host():
		_critical.rpc(begin)


@rpc("authority", "reliable")
func _critical(begin: bool) -> void:
	boss.net_critical(begin)


# ------------------------------------------------------------------ client -> host

## A hit this machine's knight landed on the replica: the host applies it to the real boss.
func forward_hit(damage: float, poise: float, stagger: int, token: int, from: Vector3, source: String) -> void:
	_hit.rpc_id(1, damage, poise, stagger, token, from, source)


@rpc("any_peer", "reliable")
func _hit(damage: float, poise: float, stagger: int, token: int, from: Vector3, source: String) -> void:
	if Net.is_host():
		boss.net_hit(damage, poise, stagger, token, from, boss.get_parent().get_node_or_null(source))


func forward_shot(distance: float) -> void:
	_shot.rpc_id(1, distance)


@rpc("any_peer", "reliable")
func _shot(distance: float) -> void:
	if Net.is_host():
		boss.on_shot(null, distance)


## kind: begin, damage or end (a critical hit by this machine's knight).
func forward_critical(kind: StringName, damage := 0.0) -> void:
	_crit.rpc_id(1, kind, damage)


@rpc("any_peer", "reliable")
func _crit(kind: StringName, damage: float) -> void:
	if not Net.is_host():
		return
	match kind:
		&"begin":
			boss.begin_critical()
		&"damage":
			boss.receive_critical(damage)
		&"end":
			boss.end_critical()
