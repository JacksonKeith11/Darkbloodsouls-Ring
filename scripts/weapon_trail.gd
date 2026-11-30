class_name WeaponTrail
extends MeshInstance3D
## A fading ribbon behind a swinging weapon. Each physics frame while `emitting`, call
## add_sample(base, tip) with the edge's two ends in world space; the ribbon is rebuilt
## from the recent samples and fades out over `lifetime`.

@export var lifetime := 0.1
@export var color := Color(1.0, 0.9, 0.75, 0.28)

var emitting := false
var _samples: Array = []   # [base, tip, age]
var _mesh := ImmediateMesh.new()


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	material_override = m


func add_sample(base: Vector3, tip: Vector3) -> void:
	if emitting:
		_samples.append([base, tip, 0.0])


func sample_count() -> int:
	return _samples.size()


func _physics_process(delta: float) -> void:
	for s in _samples:
		s[2] += delta
	while not _samples.is_empty() and _samples[0][2] > lifetime:
		_samples.pop_front()
	_mesh.clear_surfaces()
	if _samples.size() < 2:
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for s in _samples:
		var a := clampf(1.0 - s[2] / lifetime, 0.0, 1.0)
		_mesh.surface_set_color(Color(color.r, color.g, color.b, color.a * a * 0.4))
		_mesh.surface_add_vertex(s[0])
		_mesh.surface_set_color(Color(color.r, color.g, color.b, color.a * a))
		_mesh.surface_add_vertex(s[1])
	_mesh.surface_end()
