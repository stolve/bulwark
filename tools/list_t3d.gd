extends SceneTree
func _init() -> void:
	for m in ClassDB.class_get_method_list("Terrain3DUtil", true):
		print("[M] ", m.name)
	quit(0)
