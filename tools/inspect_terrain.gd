extends SceneTree
# Headless probe of the Terrain3D GDExtension API surface.


func _init() -> void:
	print("[T3D] class exists: ", ClassDB.class_exists("Terrain3D"))
	for cls in ["Terrain3D", "Terrain3DData", "Terrain3DMaterial", "Terrain3DAssets", "Terrain3DCollision"]:
		if not ClassDB.class_exists(cls):
			print("[T3D] MISSING: ", cls)
			continue
		var methods := []
		for m in ClassDB.class_get_method_list(cls, true):
			methods.append(m.name)
		var props := []
		for p in ClassDB.class_get_property_list(cls, true):
			if p.usage & PROPERTY_USAGE_EDITOR:
				props.append(p.name)
		print("[T3D] %s props: %s" % [cls, str(props)])
		print("[T3D] %s methods: %s" % [cls, str(methods)])
	quit(0)
