class_name Hurtbox
extends Area3D
## A volume that can be hit. Forwards hits to its target (the nearest ancestor with take_hit()).
##
## The target decides whether the hit counts (i-frames, already hit by this attack),
## by returning true or false from take_hit(hitbox, hurtbox).

## Extra damage multiplier for this part (e.g. 1.25 for a weak spot).
@export var damage_multiplier := 1.0

var target: Node
var _debug: Array[MeshInstance3D] = []


func _ready() -> void:
	monitoring = false
	monitorable = true
	target = get_parent()
	while target != null and not target.has_method("take_hit"):
		target = target.get_parent()
	if target == null:
		push_warning("Hurtbox %s has no ancestor with take_hit(); it can't be hit" % get_path())
	_debug = DebugShapes.build(self, Color(0.2, 0.6, 1.0, 0.22))
	Game.debug_boxes_changed.connect(_on_debug)


func receive(hitbox: Hitbox) -> bool:
	if target == null:
		return false
	return target.take_hit(hitbox, self)


func _on_debug(v: bool) -> void:
	for mi in _debug:
		mi.visible = v
