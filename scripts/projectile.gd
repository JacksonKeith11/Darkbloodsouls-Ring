class_name Projectile
extends Hitbox
## A travelling hitbox: the greatsword's Moonlight Wave. A glowing crescent that flies
## straight ahead, hits each target once, and fades out at the end of its range.
## Fast enough to skip past things, so it relies on Hitbox's in-between checks.

var velocity := Vector3.ZERO
var max_range := 16.0
var _travelled := 0.0
var _visual: MeshInstance3D
var _light: OmniLight3D
var _mat: StandardMaterial3D


## Call before adding to the tree.
func setup(dir: Vector3, speed: float, reach: float, width := 2.6) -> void:
	velocity = dir.normalized() * speed
	max_range = reach
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, 1.4, 0.8)
	cs.shape = box
	add_child(cs)
	_visual = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.05
	torus.outer_radius = 1.25
	torus.rings = 24
	torus.ring_segments = 8
	_visual.mesh = torus
	_visual.scale = Vector3(width / 2.4, 1.0, 0.55)
	_visual.rotation.x = PI / 2.0  # stand the ring up, facing the way it flies
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.albedo_color = Color(0.7, 0.85, 1.0, 0.85)
	_visual.material_override = _mat
	_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_visual)
	_light = OmniLight3D.new()
	_light.light_color = Color(0.6, 0.8, 1.0)
	_light.light_energy = 2.5
	_light.omni_range = 5.0
	add_child(_light)


func _ready() -> void:
	super._ready()
	look_at(global_position + velocity, Vector3.UP)
	active = true


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	global_position += velocity * delta
	_travelled += velocity.length() * delta
	var fade := clampf((max_range - _travelled) / 3.0, 0.0, 1.0)
	_mat.albedo_color.a = 0.85 * fade
	_light.light_energy = 2.5 * fade
	if _travelled >= max_range:
		queue_free()
