extends SceneTree
# Headless tool: prints bounding boxes and animation info for downloaded models.
# Run: godot --headless --path . -s tools/inspect_models.gd


func _init() -> void:
	var paths := [
		"res://assets/monsters/big/Orc.gltf",
		"res://assets/monsters/big/Demon.gltf",
		"res://assets/monsters/big/Ninja.gltf",
		"res://assets/monsters/big/Yeti.gltf",
		"res://assets/monsters/blob/GreenSpikyBlob.gltf",
	]
	for p in paths:
		var ps: PackedScene = load(p)
		if ps == null:
			print("[INSPECT] FAILED to load %s" % p)
			continue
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
		var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false)
		var anims := []
		if ap:
			anims = ap.get_animation_list()
		print("[INSPECT] %s size=%s pos=%s anims=%s" % [
			p.get_file(), str(aabb.size), str(aabb.position), str(anims)])
		n.queue_free()
	quit(0)
