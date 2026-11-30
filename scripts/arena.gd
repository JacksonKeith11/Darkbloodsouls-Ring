extends Node3D
## Builds the arena round the fight:
##   - the shader floor
##   - three steps up to a platform
##   - a ring of 16 columns with lintels (two have fallen, their lintels lying as rubble)
##   - a parapet
##   - eight braziers with firelight and embers
##   - gothic spires in the fog beyond
##   - ash drifting through the air
##   - the invisible wall that keeps the fight on the plaza
## The pieces come from assets/arena/arena.glb (built by assets/arena/source/build_arena.py).

const PARTS := "res://assets/arena/arena.glb"
const COLUMN_R := 25.4
const BAYS := 16
const PLATFORM_Z := 0.9
## Height of a column's top above the platform (plinth, shaft, capital).
const COLUMN_TOP := 7.27
## Bays whose column has fallen (their lintels lie as rubble instead).
const BROKEN := [3, 11]

## The fight stays inside this radius.
@export var fight_radius := 22.0
@export var brazier_energy := 2.6

var _parts := {}
var _stone: StandardMaterial3D
var _dark_stone: StandardMaterial3D
var _bronze: StandardMaterial3D
var _silhouette: StandardMaterial3D
var _fires: Array[OmniLight3D] = []
var _t := 0.0


func _ready() -> void:
	_load_parts()
	_make_materials()
	_floor()
	_place(&"steps", Transform3D.IDENTITY, _stone)
	_place(&"parapet", Transform3D(Basis.IDENTITY, Vector3(0, PLATFORM_Z, 0)), _stone)
	_colonnade()
	_braziers()
	_spires()
	_ash()
	_boundary()


func _process(delta: float) -> void:
	_t += delta
	for i in _fires.size():
		# a cheap flicker: two sines out of step per fire
		var f := 0.82 + 0.1 * sin(_t * 9.0 + i * 1.7) + 0.08 * sin(_t * 23.0 + i * 4.1)
		_fires[i].light_energy = brazier_energy * f


func _load_parts() -> void:
	var scene: Node = load(PARTS).instantiate()
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		_parts[StringName(mi.name)] = mi.mesh
	scene.free()


func _make_materials() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.08
	noise.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	var nrm := NoiseTexture2D.new()
	nrm.noise = noise
	nrm.seamless = true
	nrm.as_normal_map = true
	nrm.bump_strength = 6.0

	_stone = StandardMaterial3D.new()
	_stone.albedo_color = Color(0.56, 0.54, 0.5)
	_stone.albedo_texture = tex
	_stone.normal_enabled = true
	_stone.normal_texture = nrm
	_stone.normal_scale = 0.6
	_stone.roughness = 0.88
	_stone.uv1_triplanar = true
	_stone.uv1_scale = Vector3(0.35, 0.35, 0.35)

	_dark_stone = _stone.duplicate()
	_dark_stone.albedo_color = Color(0.2, 0.21, 0.24)

	_silhouette = StandardMaterial3D.new()
	_silhouette.albedo_color = Color(0.09, 0.1, 0.13)
	_silhouette.roughness = 1.0

	_bronze = StandardMaterial3D.new()
	_bronze.albedo_color = Color(0.5, 0.34, 0.18)
	_bronze.metallic = 0.85
	_bronze.roughness = 0.38


func _floor() -> void:
	var mesh_node: MeshInstance3D = get_node("../Floor/Mesh")
	var plane := PlaneMesh.new()
	plane.size = Vector2(64, 64)
	plane.subdivide_width = 1
	plane.subdivide_depth = 1
	mesh_node.mesh = plane
	mesh_node.position.y = 0.0
	var noise := FastNoiseLite.new()
	noise.frequency = 0.05
	noise.fractal_octaves = 5
	var detail := NoiseTexture2D.new()
	detail.noise = noise
	detail.seamless = true
	var detail_n := NoiseTexture2D.new()
	detail_n.noise = noise
	detail_n.seamless = true
	detail_n.as_normal_map = true
	detail_n.bump_strength = 4.0
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/floor.gdshader")
	m.set_shader_parameter("detail", detail)
	m.set_shader_parameter("detail_normal", detail_n)
	mesh_node.material_override = m


func _place(part: StringName, xform: Transform3D, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _parts[part]
	mi.material_override = material
	mi.transform = xform
	add_child(mi)
	return mi


func _colonnade() -> void:
	var bay := TAU / BAYS
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for i in BAYS:
		var a := bay * i
		var pos := Vector3(cos(a), 0, sin(a)) * COLUMN_R + Vector3(0, PLATFORM_Z, 0)
		var basis := Basis(Vector3.UP, -a)
		var broken := i in BROKEN
		_place(&"column_broken" if broken else &"column", Transform3D(basis, pos), _stone)
		# the lintel from this column to the next, unless either end has fallen
		if not broken and not ((i + 1) % BAYS) in BROKEN:
			# the lintel's arc runs from 0 to -22.5 degrees once imported (glTF mirrors the angle),
			# so turn it to span from this column to the next
			_place(&"lintel", Transform3D(Basis(Vector3.UP, -(a + bay)), Vector3(0, PLATFORM_Z + COLUMN_TOP, 0)), _stone)
		if broken:
			var r_pos := Vector3(cos(a + bay * 0.5), 0, sin(a + bay * 0.5)) * (COLUMN_R + 0.6) + Vector3(0, PLATFORM_Z, 0)
			_place(&"rubble", Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), r_pos), _stone)


func _braziers() -> void:
	var bay := TAU / BAYS
	for i in 8:
		var a := bay * (i * 2 + 1) - bay * 0.5  # halfway between two columns
		var pos := Vector3(cos(a), 0, sin(a)) * (COLUMN_R - 1.6) + Vector3(0, PLATFORM_Z, 0)
		var xf := Transform3D(Basis(Vector3.UP, -a), pos)
		_place(&"brazier", xf, _dark_stone)
		_place(&"brazier_bowl", xf, _bronze)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.58, 0.25)
		light.light_energy = brazier_energy
		light.omni_range = 11.0
		light.omni_attenuation = 1.4
		light.shadow_enabled = false
		light.position = pos + Vector3(0, 1.8, 0)
		add_child(light)
		_fires.append(light)
		_fire(pos + Vector3(0, 1.32, 0))


func _fire(at: Vector3) -> void:
	# flames: additive orange quads rising and shrinking
	var flames := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.32, 0.32)
	flames.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	flames.material_override = m
	flames.amount = 26
	flames.lifetime = 0.7
	flames.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	flames.emission_sphere_radius = 0.22
	flames.direction = Vector3.UP
	flames.spread = 12.0
	flames.initial_velocity_min = 0.6
	flames.initial_velocity_max = 1.2
	flames.gravity = Vector3(0, 0.8, 0)
	flames.scale_amount_min = 0.8
	flames.scale_amount_max = 1.6
	var size := Curve.new()
	size.add_point(Vector2(0, 1))
	size.add_point(Vector2(1, 0.2))
	flames.scale_amount_curve = size
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.75, 0.3, 0.9))
	ramp.set_color(1, Color(0.9, 0.2, 0.05, 0.0))
	flames.color_ramp = ramp
	flames.position = at
	add_child(flames)
	# embers drifting up out of it
	var embers := CPUParticles3D.new()
	var eq := QuadMesh.new()
	eq.size = Vector2(0.04, 0.04)
	embers.mesh = eq
	embers.material_override = m
	embers.amount = 10
	embers.lifetime = 3.0
	embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	embers.emission_sphere_radius = 0.25
	embers.direction = Vector3.UP
	embers.spread = 25.0
	embers.initial_velocity_min = 0.5
	embers.initial_velocity_max = 1.4
	embers.gravity = Vector3(0.15, 0.2, 0)
	var eramp := Gradient.new()
	eramp.set_color(0, Color(1.0, 0.6, 0.2, 1.0))
	eramp.set_color(1, Color(1.0, 0.3, 0.1, 0.0))
	embers.color_ramp = eramp
	embers.position = at + Vector3(0, 0.2, 0)
	add_child(embers)


func _soft_dot() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 64
	return t


func _spires() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for i in 18:
		var a := TAU * i / 18.0 + rng.randf_range(-0.1, 0.1)
		var r := rng.randf_range(115.0, 170.0)
		var w := rng.randf_range(5.0, 9.0)
		var h := rng.randf_range(40.0, 85.0)
		var pos := Vector3(cos(a), -2.0, sin(a)) * Vector3(r, 1, r)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3(w, h, w)), pos)
		var mi := _place(&"spire", xf, _silhouette)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _ash() -> void:
	var ash := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	ash.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(0.75, 0.74, 0.72, 0.5)
	m.albedo_texture = _soft_dot()
	ash.material_override = m
	ash.amount = 160
	ash.lifetime = 12.0
	ash.preprocess = 12.0
	ash.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	ash.emission_box_extents = Vector3(28, 6, 28)
	ash.direction = Vector3(0.3, -1, 0.1)
	ash.spread = 30.0
	ash.initial_velocity_min = 0.1
	ash.initial_velocity_max = 0.35
	ash.gravity = Vector3(0.05, -0.08, 0.02)
	ash.position = Vector3(0, 6, 0)
	add_child(ash)


## Invisible wall round the plaza so nobody walks off it.
func _boundary() -> void:
	var segments := 48
	for i in segments:
		var a := TAU * (i + 0.5) / segments
		var wall := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(TAU * fight_radius / segments + 0.4, 6.0, 0.6)
		cs.shape = b
		cs.position.y = 3.0
		wall.add_child(cs)
		wall.position = Vector3(cos(a), 0, sin(a)) * (fight_radius + 0.3)
		wall.rotation.y = -a + PI / 2.0
		add_child(wall)
