extends SceneTree
func _init() -> void:
	var ps: PackedScene = load("res://assets/buildings/Bell_Tower.fbx")
	if ps == null:
		print("[INSPECT] FAILED to load")
		quit(1)
		return
	var n: Node3D = ps.instantiate()
	root.add_child(n)
	var aabb := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var a: AABB = mi.global_transform * mi.get_aabb()
		if first:
			aabb = a
			first = false
		else:
			aabb = aabb.merge(a)
		var mesh: Mesh = mi.mesh
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s)
			if mat is StandardMaterial3D and mat.albedo_texture != null:
				print("[INSPECT] surface has texture: ", mat.albedo_texture.resource_path)
	print("[INSPECT] size=%s pos=%s" % [str(aabb.size), str(aabb.position)])
	quit(0)
