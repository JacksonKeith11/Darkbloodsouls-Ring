class_name Hitbox
extends Area3D
## A volume that deals damage while active.
##
## Turn it on for an attack's active frames. It hits each target at most once per
## activation, and every hitbox sharing an attack `token` counts as one attack, so a
## fist plus its shockwave can't both land on the same dodge.

signal landed(hurtbox: Hurtbox)

@export var damage := 10.0
## 0 = no flinch, 1 = stagger, 2 = knockdown.
@export var stagger := 1
@export var knockback := 4.0
## Fills the target's poise meter (enemies that can be staggered).
@export var poise_damage := 0.0

## The attacker: never hit, and used for knockback direction.
var source: Node3D
## Shared by every hitbox swung in the same attack; set by the attacker each time.
var token := 0
var active := false:
	set = set_active

var _already_hit := {}
var _last_xform := Transform3D()
var _has_last := false
var _extent := 0.2
var _debug: Array[MeshInstance3D] = []
var _mat_on: StandardMaterial3D


func _ready() -> void:
	monitoring = true
	monitorable = false
	_mat_on = DebugShapes.material(Color(1.0, 0.15, 0.1, 0.45))
	Game.debug_boxes_changed.connect(_on_debug)
	refresh_shape()


## Call after resizing a collision shape (the player's weapon hitbox changes with each
## form): the in-between checks step by the shape's smallest size, and the F1 debug mesh
## copies the shape's size when it's built.
func refresh_shape() -> void:
	for mi in _debug:
		mi.queue_free()
	_debug = DebugShapes.build(self, _mat_on.albedo_color)
	_extent = _smallest_extent()
	_refresh_debug()


func set_active(value: bool) -> void:
	if value and not active:
		_already_hit.clear()
		_has_last = false
	active = value
	_refresh_debug()


## Start a fresh hit while staying active (multi-hit moves): everything can be hit again,
## and the new token makes it count as a separate attack.
func rearm() -> void:
	_already_hit.clear()
	token = Time.get_ticks_usec() + randi() % 1000


func _physics_process(_delta: float) -> void:
	if not active:
		return
	var areas: Array = get_overlapping_areas()
	# A fast swing can move further than its own size in one physics frame and skip
	# straight past a target, so also test the positions in between.
	var now := global_transform
	if _has_last:
		var moved := now.origin.distance_to(_last_xform.origin)
		if moved > _extent * 0.5:
			var steps := mini(ceili(moved / (_extent * 0.5)), 16)
			for i in range(1, steps):
				for a in _areas_at(_last_xform.interpolate_with(now, float(i) / steps)):
					if not areas.has(a):
						areas.append(a)
	_last_xform = now
	_has_last = true
	for area in areas:
		if not area is Hurtbox:
			continue
		var target: Node = area.target
		if target == null or target == source or _already_hit.has(target):
			continue
		if area.receive(self):
			_already_hit[target] = true
			landed.emit(area)


func _areas_at(xform: Transform3D) -> Array:
	var out := []
	var space := get_world_3d().direct_space_state
	for child in get_children():
		if child is CollisionShape3D and child.shape:
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = child.shape
			q.transform = xform * child.transform
			q.collision_mask = collision_mask
			q.collide_with_areas = true
			q.collide_with_bodies = false
			for hit in space.intersect_shape(q, 8):
				out.append(hit.collider)
	return out


func _smallest_extent() -> float:
	var e := INF
	for child in get_children():
		if not child is CollisionShape3D or child.shape == null:
			continue
		var sh: Shape3D = child.shape
		if sh is SphereShape3D or sh is CapsuleShape3D:
			e = minf(e, sh.radius * 2.0)
		elif sh is BoxShape3D:
			e = minf(e, minf(sh.size.x, minf(sh.size.y, sh.size.z)))
	return e if e < INF else 0.2


func _refresh_debug() -> void:
	for mi in _debug:
		mi.visible = Game.debug_boxes and active
		mi.material_override = _mat_on


func _on_debug(_v: bool) -> void:
	_refresh_debug()
