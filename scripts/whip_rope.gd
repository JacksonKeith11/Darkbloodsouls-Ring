class_name WhipRope
extends Node3D
## The whip's blades on a simulated cord. A chain of points (verlet) is pulled toward
## where a straight whip would be, firmly near the handle and loosely at the tip, so it
## trails behind swings and curls as it changes direction. Purely visual: the hitbox stays
## a straight box along the whip's full reach.

@export var segments := 17
@export var segment_length := 0.155
## Pull toward the straight pose, at the handle and at the tip.
@export var stiffness_base := 0.5
@export var stiffness_tip := 0.1
@export var damping := 0.86
@export var gravity := 9.8
## Where the cord leaves the handle, along the grip bone.
@export var handle_length := 0.25

var anchor: Node3D
var _points: Array[Vector3] = []
var _prev: Array[Vector3] = []
var _pieces: Array[MeshInstance3D] = []


func _ready() -> void:
	top_level = true
	var blade := BoxMesh.new()
	blade.size = Vector3(0.02, segment_length * 0.82, 0.05)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.86, 0.9)
	mat.metallic = 0.6
	mat.roughness = 0.3
	blade.material = mat
	for i in segments:
		var mi := MeshInstance3D.new()
		mi.mesh = blade
		add_child(mi)
		_pieces.append(mi)


## Snap the cord straight (when the whip first appears).
func reset_pose() -> void:
	_points.clear()
	_prev.clear()
	for i in segments + 1:
		var p := _rest(i)
		_points.append(p)
		_prev.append(p)


## Straighten the cord on the next frame (when the whip appears or the form changes).
func straighten() -> void:
	_points.clear()


func tip_offset_from_straight() -> float:
	if _points.is_empty():
		return 0.0
	return _points[-1].distance_to(_rest(segments))


func _rest(i: int) -> Vector3:
	var t := anchor.global_transform
	return t.origin + t.basis.y.normalized() * (handle_length + segment_length * i)


func _process(delta: float) -> void:
	if anchor == null or not is_visible_in_tree():
		return
	if _points.size() != segments + 1:
		reset_pose()
	delta = minf(delta, 1.0 / 30.0)
	_points[0] = _rest(0)
	for i in range(1, segments + 1):
		var p := _points[i]
		var vel := (p - _prev[i]) * damping
		_prev[i] = p
		var k := lerpf(stiffness_base, stiffness_tip, float(i) / segments)
		p += vel + Vector3.DOWN * gravity * delta * delta
		p += (_rest(i) - p) * k
		_points[i] = p
	for _iter in 3:
		for i in range(1, segments + 1):
			var d := _points[i] - _points[i - 1]
			var len := d.length()
			if len > 0.0001:
				_points[i] = _points[i - 1] + d / len * segment_length
	for i in segments:
		var a := _points[i]
		var b := _points[i + 1]
		var dir := (b - a).normalized()
		var piece := _pieces[i]
		piece.global_position = (a + b) * 0.5
		if dir.length() > 0.5:
			piece.global_basis = Basis(Quaternion(Vector3.UP, dir))
