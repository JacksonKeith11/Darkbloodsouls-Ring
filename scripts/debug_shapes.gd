class_name DebugShapes
extends RefCounted
## Builds see-through meshes for an Area3D's collision shapes so hit/hurtboxes can be shown with F1.


static func build(area: Area3D, color: Color) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in area.get_children():
		if not child is CollisionShape3D or child.shape == null:
			continue
		var mesh := _mesh_for(child.shape)
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.transform = child.transform
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.material_override = material(color)
		mi.visible = Game.debug_boxes
		area.add_child(mi)
		out.append(mi)
	return out


static func material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = true
	m.render_priority = 10
	return m


static func _mesh_for(shape: Shape3D) -> Mesh:
	if shape is SphereShape3D:
		var s := SphereMesh.new()
		s.radius = shape.radius
		s.height = shape.radius * 2.0
		s.radial_segments = 16
		s.rings = 8
		return s
	if shape is CapsuleShape3D:
		var c := CapsuleMesh.new()
		c.radius = shape.radius
		c.height = shape.height
		c.radial_segments = 16
		c.rings = 4
		return c
	if shape is BoxShape3D:
		var b := BoxMesh.new()
		b.size = shape.size
		return b
	return null
