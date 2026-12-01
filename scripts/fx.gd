class_name Fx
extends RefCounted
## One-shot particle bursts for hits.
##   Fx.burst(get_tree().current_scene, point, &"stone")   # chips off the golem
##   &"sparks" iron struck (the Executioner)
##   &"blood"  the knight being hit
##   &"crit"   a critical hit: a big spray of chips and sparks with a flash of light
##   &"mist"   the faint grey haze a quickstep leaves behind
## Also: muzzle() and tracer() for the gun, dust() for the golem's impacts, and soft_dot(),
## the round fading sprite the mist, flames and ash are drawn with.

static var _soft_dot: GradientTexture2D


static func burst(parent: Node, at: Vector3, kind: StringName, toward := Vector3.UP) -> void:
	match kind:
		&"mist":
			_mist(parent, at)
		&"stone":
			_spray(parent, at, toward, Color(0.36, 0.34, 0.31), 14, 0.07, 3.0, 6.5, 0.7)
			_spray(parent, at, toward, Color(1.0, 0.6, 0.2), 8, 0.025, 4.0, 8.0, 0.35, true)
		&"sparks":
			_spray(parent, at, toward, Color(1.0, 0.72, 0.32), 22, 0.025, 4.0, 10.0, 0.45, true)
			_spray(parent, at, toward, Color(0.3, 0.3, 0.33), 6, 0.05, 2.0, 4.0, 0.5)
		&"blood":
			_spray(parent, at, toward, Color(0.35, 0.02, 0.02), 18, 0.05, 2.0, 4.5, 0.8)
		&"crit":
			_spray(parent, at, toward, Color(0.36, 0.34, 0.31), 40, 0.1, 3.0, 9.0, 1.0)
			_spray(parent, at, toward, Color(1.0, 0.55, 0.15), 30, 0.035, 5.0, 11.0, 0.6, true)
			_flash_light(parent, at, Color(1.0, 0.55, 0.2), 6.0, 7.0, 0.5)


## A gunshot's flash: a burst of sparks and a blink of light at the muzzle.
static func muzzle(parent: Node, at: Vector3, dir: Vector3) -> void:
	_spray(parent, at, dir, Color(1.0, 0.75, 0.35), 12, 0.03, 4.0, 9.0, 0.18, true)
	_flash_light(parent, at, Color(1.0, 0.75, 0.4), 5.0, 5.0, 0.08)


## A cloud of grit thrown up where the golem's fist, foot or burst hits the ground.
static func dust(parent: Node, at: Vector3, radius: float) -> void:
	var p := CPUParticles3D.new()
	var m := BoxMesh.new()
	m.size = Vector3.ONE * 0.12
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.33, 0.29)
	m.material = mat
	p.mesh = m
	p.amount = int(40 + radius * 15)
	p.one_shot = true
	p.explosiveness = 0.95
	p.lifetime = 1.1
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 6.0
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.6
	parent.add_child(p)
	p.global_position = at
	p.emitting = true
	p.get_tree().create_timer(2.0).timeout.connect(p.queue_free)


## A round sprite that fades to nothing at its edge (shared; don't modify it).
static func soft_dot() -> Texture2D:
	if _soft_dot == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_soft_dot = GradientTexture2D.new()
		_soft_dot.gradient = g
		_soft_dot.fill = GradientTexture2D.FILL_RADIAL
		_soft_dot.fill_from = Vector2(0.5, 0.5)
		_soft_dot.fill_to = Vector2(0.5, 0.0)
		_soft_dot.width = 64
		_soft_dot.height = 64
	return _soft_dot


static func _flash_light(parent: Node, at: Vector3, color: Color, energy: float, reach: float, fade: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	parent.add_child(light)
	light.global_position = at
	var t := light.create_tween()
	t.tween_property(light, "light_energy", 0.0, fade)
	t.tween_callback(light.queue_free)


## A bullet's streak from the muzzle to where it hit, fading in a few frames.
static func tracer(parent: Node, from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.05:
		return
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.012
	c.bottom_radius = 0.012
	c.height = length
	c.radial_segments = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.85, 0.55, 0.9)
	c.material = mat
	mi.mesh = c
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = (from + to) * 0.5
	mi.global_basis = Basis(Quaternion(Vector3.UP, (to - from).normalized()))
	var t := mi.create_tween()
	t.tween_property(mat, "albedo_color:a", 0.0, 0.1)
	t.tween_callback(mi.queue_free)


static func _mist(parent: Node, at: Vector3) -> void:
	var p := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.6, 0.6)
	p.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = soft_dot()  # a soft round puff
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	p.material_override = mat
	p.amount = 10
	p.one_shot = true
	p.explosiveness = 0.9
	p.lifetime = 0.55
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.35
	p.direction = Vector3.UP
	p.spread = 90.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.8
	p.gravity = Vector3(0, 0.4, 0)
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.6
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.72, 0.74, 0.8, 0.22))
	ramp.set_color(1, Color(0.72, 0.74, 0.8, 0.0))
	p.color_ramp = ramp
	parent.add_child(p)
	p.global_position = at
	p.emitting = true
	p.get_tree().create_timer(0.9).timeout.connect(p.queue_free)


static func _spray(parent: Node, at: Vector3, toward: Vector3, color: Color, amount: int, size: float,
		speed_min: float, speed_max: float, lifetime: float, glow := false) -> void:
	var p := CPUParticles3D.new()
	var m := BoxMesh.new()
	m.size = Vector3.ONE * size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if glow:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 3.0
	m.material = mat
	p.mesh = m
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 1.0
	p.lifetime = lifetime
	p.direction = toward.normalized() if toward.length() > 0.01 else Vector3.UP
	p.spread = 55.0
	p.initial_velocity_min = speed_min
	p.initial_velocity_max = speed_max
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.4
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	parent.add_child(p)
	p.global_position = at
	p.emitting = true
	p.get_tree().create_timer(lifetime + 0.3).timeout.connect(p.queue_free)
