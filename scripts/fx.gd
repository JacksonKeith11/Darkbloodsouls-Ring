class_name Fx
extends RefCounted
## One-shot particle bursts for hits.
##   Fx.burst(get_tree().current_scene, point, &"stone")   # chips off the golem
##   &"blood"  the knight being hit
##   &"crit"   a critical hit: a big spray of chips and sparks with a flash of light


static func burst(parent: Node, at: Vector3, kind: StringName, toward := Vector3.UP) -> void:
	match kind:
		&"stone":
			_spray(parent, at, toward, Color(0.36, 0.34, 0.31), 14, 0.07, 3.0, 6.5, 0.7)
			_spray(parent, at, toward, Color(1.0, 0.6, 0.2), 8, 0.025, 4.0, 8.0, 0.35, true)
		&"blood":
			_spray(parent, at, toward, Color(0.35, 0.02, 0.02), 18, 0.05, 2.0, 4.5, 0.8)
		&"crit":
			_spray(parent, at, toward, Color(0.36, 0.34, 0.31), 40, 0.1, 3.0, 9.0, 1.0)
			_spray(parent, at, toward, Color(1.0, 0.55, 0.15), 30, 0.035, 5.0, 11.0, 0.6, true)
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.55, 0.2)
			light.light_energy = 6.0
			light.omni_range = 7.0
			parent.add_child(light)
			light.global_position = at
			var t := light.create_tween()
			t.tween_property(light, "light_energy", 0.0, 0.5)
			t.tween_callback(light.queue_free)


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
