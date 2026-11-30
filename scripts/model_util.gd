class_name ModelUtil
extends RefCounted
## Helpers for the models generated in Blender (assets/*/source).


## The models keep their colours in vertex colours, which Godot's glTF import doesn't
## switch on by itself. Call on every MeshInstance3D under `root`.
static func use_vertex_colours(root: Node) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var m: Material = mi.get_active_material(i)
			if m is BaseMaterial3D:
				var dup: BaseMaterial3D = m.duplicate()
				dup.vertex_color_use_as_albedo = true
				dup.vertex_color_is_srgb = true
				mi.set_surface_override_material(i, dup)
